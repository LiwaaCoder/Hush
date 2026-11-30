import Combine
import CryptoKit
import Foundation
import Network
import Security

/// The Mac side of the iPhone link. Only listens once you turn it on.
@MainActor final class PhoneLink: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var pairing: Pairing?
    @Published private(set) var problem: String?

    private struct Saved: Codable { var pairing: Pairing; var activityToken: String?; var startToken: String? }
    private let store: Store
    private var saved: Saved?
    private var listener: NWListener?
    private var peers: [ObjectIdentifier: NWConnection] = [:]
    private var bag: Set<AnyCancellable> = []
    private let pusher = Pusher()
    private let file = Prefs.folder.appendingPathComponent("iphone.json")

    init(store: Store) {
        self.store = store
        if let d = try? Data(contentsOf: file) { saved = try? JSONDecoder().decode(Saved.self, from: d) }
        pairing = saved?.pairing
        store.$sessions.removeDuplicates().throttle(for: .milliseconds(400), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] s in self?.broadcast(s) }.store(in: &bag)
        Prefs.shared.$phoneOn.removeDuplicates().sink { [weak self] on in on ? self?.start() : self?.stop() }.store(in: &bag)
    }

    private func save() {
        guard let saved, let d = try? JSONEncoder().encode(saved) else { try? FileManager.default.removeItem(at: file); return }
        FileManager.default.createFile(atPath: file.path, contents: d, attributes: [.posixPermissions: 0o600])
    }

    private func start() {
        if saved == nil {
            var key = Data(count: 32)
            guard key.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }) == errSecSuccess else { return }
            saved = Saved(pairing: .init(service: "hush-" + UUID().uuidString.prefix(8).lowercased(), key: key))
            save()
        }
        pairing = saved!.pairing
        guard listener == nil, let l = try? NWListener(using: Link.parameters(key: saved!.pairing.key)) else { return }
        l.service = .init(name: saved!.pairing.service, type: Link.service)
        l.newConnectionHandler = { [weak self] c in MainActor.assumeIsolated { self?.accept(c) } }
        l.stateUpdateHandler = { [weak self] s in
            MainActor.assumeIsolated {
                switch s {
                case .failed(let e): self?.problem = "Couldn't open the link (\(e.localizedDescription))."; self?.listener = nil
                case .waiting: self?.problem = "Allow Hush under System Settings, Privacy, Local Network."
                case .ready: self?.problem = nil
                default: break
                }
            }
        }
        l.start(queue: .main)
        listener = l
    }
    private func stop() {
        listener?.cancel(); listener = nil
        peers.values.forEach { $0.cancel() }; peers = [:]; connected = false
    }
    /// Forget the phone: new key, every old code stops working.
    func unpair() {
        stop(); saved = nil; pairing = nil; save()
        if Prefs.shared.phoneOn { start() }
    }

    private func accept(_ c: NWConnection) {
        let id = ObjectIdentifier(c)
        c.stateUpdateHandler = { [weak self] s in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch s {
                case .ready:
                    self.peers[id] = c; self.connected = true
                    Link.send(Wire(snapshot: self.snapshot(self.store.sessions)), on: c)
                    Link.receive(on: c) { w in MainActor.assumeIsolated { self.got(w, c) } }
                case .failed, .cancelled:
                    self.peers[id] = nil; self.connected = !self.peers.isEmpty
                    c.stateUpdateHandler = nil
                default: break
                }
            }
        }
        c.start(queue: .main)
    }
    private func got(_ w: Wire, _ c: NWConnection) {
        if let a = w.answer {
            let ok = store.answer(a.ask, choices: a.choices, text: a.text)
            Link.send(ok ? Wire(acceptedAsk: a.ask) : Wire(rejectedAsk: a.ask), on: c)
        }
        if let t = w.activityToken { saved?.activityToken = t.isEmpty ? nil : t; save() }
        if let t = w.startToken { saved?.startToken = t; save() }
    }
    private func snapshot(_ s: [SessionState]) -> Snapshot {
        var s = s
        // Big payloads stay on the Mac.
        for i in s.indices { s[i].snippet = nil; s[i].note = nil; if let d = s[i].ask?.detail, d.count > 4000 { s[i].ask?.detail = String(d.prefix(4000)) + "\n… (see the rest on your Mac)"; s[i].ask?.risk = .risky } }
        return Snapshot(mac: Host.current().localizedName ?? "Mac", sessions: s)
    }
    private func broadcast(_ s: [SessionState]) {
        guard Prefs.shared.phoneOn else { return }
        let wire = Wire(snapshot: snapshot(s))
        peers.values.forEach { Link.send(wire, on: $0) }
        if peers.isEmpty { pusher.push(s.focus.map(LiveState.init), activity: saved?.activityToken, start: saved?.startToken) }
    }
}

/// Optional: keeps the iPhone's Dynamic Island alive while the app sleeps, using your own Apple push key.
@MainActor final class Pusher {
    private var lastKey = ""
    private var lastSent = Date.distantPast
    private var jwt: (String, Date)?

    func push(_ state: LiveState?, activity: String?, start: String?) {
        let p = Prefs.shared
        guard !p.apnsKeyPath.isEmpty, !p.apnsKeyID.isEmpty, !p.apnsTeam.isEmpty, activity != nil || start != nil else { return }
        // Only moments that matter: a question, a finish, a new task; otherwise once a minute.
        let key = [state?.askID, state?.phase.rawValue, state?.title].compactMap { $0 }.joined(separator: "|")
        guard key != lastKey || Date().timeIntervalSince(lastSent) > 60 else { return }
        let matter = key != lastKey
        lastKey = key; lastSent = .now

        var aps: [String: Any] = ["timestamp": Int(Date().timeIntervalSince1970)]
        let token: String
        if let activity {
            token = activity
            aps["event"] = state == nil ? "end" : "update"
        } else if let start, state != nil {
            token = start
            aps["event"] = "start"; aps["attributes-type"] = "HushAttributes"; aps["attributes"] = ["mac": Host.current().localizedName ?? "Mac"]
        } else { return }
        if let state, let d = try? JSONEncoder().encode(state), let o = try? JSONSerialization.jsonObject(with: d) {
            aps["content-state"] = o
            if state.phase != .working || aps["event"] as? String == "start" { aps["alert"] = ["title": state.title, "body": state.askTitle ?? state.line] }
        }
        guard let bearer = token_(p), let body = try? JSONSerialization.data(withJSONObject: ["aps": aps]),
              token.allSatisfy(\.isHexDigit), let url = URL(string: "https://api.sandbox.push.apple.com/3/device/\(token)") else { return }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"; r.httpBody = body
        r.setValue("bearer \(bearer)", forHTTPHeaderField: "authorization")
        r.setValue("liveactivity", forHTTPHeaderField: "apns-push-type")
        r.setValue((Bundle.main.bundleIdentifier ?? "") + ".phone.push-type.liveactivity", forHTTPHeaderField: "apns-topic")
        r.setValue(matter ? "10" : "5", forHTTPHeaderField: "apns-priority")
        URLSession.shared.dataTask(with: r) { d, resp, e in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code != 200 { NSLog("Hush push: \(code) \(String(decoding: d ?? Data(), as: UTF8.self)) \(e?.localizedDescription ?? "")") }
        }.resume()
    }
    private func token_(_ p: Prefs) -> String? {
        if let (t, at) = jwt, Date().timeIntervalSince(at) < 2400 { return t }
        guard let pem = try? String(contentsOfFile: p.apnsKeyPath, encoding: .utf8), let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) else { return nil }
        func b64(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
        let head = b64(Data("{\"alg\":\"ES256\",\"kid\":\"\(p.apnsKeyID)\"}".utf8))
        let claims = b64(Data("{\"iss\":\"\(p.apnsTeam)\",\"iat\":\(Int(Date().timeIntervalSince1970))}".utf8))
        guard let sig = try? key.signature(for: Data("\(head).\(claims)".utf8)) else { return nil }
        let t = "\(head).\(claims).\(b64(sig.rawRepresentation))"
        jwt = (t, .now)
        return t
    }
}
