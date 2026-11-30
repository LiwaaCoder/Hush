import ActivityKit
import Foundation
import Network
import Security
import UIKit

@MainActor final class MacLink: ObservableObject {
    static let shared = MacLink()
    @Published private(set) var pairing: Pairing?
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var connected = false
    @Published private(set) var sending: String?
    @Published var missed = false

    private var connection: NWConnection?
    private var retry: Task<Void, Never>?
    private var acks: [String: (Bool) -> Void] = [:]
    private var activity: Activity<HushAttributes>?
    private var activityToken: String?
    private var startToken: String?

    private init() {
        if let d = Vault.load() { pairing = try? JSONDecoder().decode(Pairing.self, from: d) }
        activity = Activity<HushAttributes>.activities.first
        for extra in Activity<HushAttributes>.activities.dropFirst() { Task { await extra.end(nil, dismissalPolicy: .immediate) } }
        if let a = activity { follow(a) }
        Task { for await t in Activity<HushAttributes>.pushToStartTokenUpdates { startToken = t.hex; send(Wire(startToken: t.hex)) } }
        Task { for await a in Activity<HushAttributes>.activityUpdates where a.id != self.activity?.id { self.activity = a; self.follow(a) } }
    }

    func pair(_ p: Pairing) {
        pairing = p
        if let d = try? JSONEncoder().encode(p) { Vault.save(d) }
        disconnect(); connect()
    }
    func forget() { pairing = nil; snapshot = nil; Vault.clear(); disconnect(); Task { await show(nil) } }

    func connect() {
        guard let p = pairing, connection == nil else { return }
        let c = NWConnection(to: .service(name: p.service, type: Link.service, domain: "local.", interface: nil), using: Link.parameters(key: p.key))
        connection = c
        c.stateUpdateHandler = { [weak self, weak c] s in
            MainActor.assumeIsolated {
                guard let self, let c, self.connection === c else { return }
                switch s {
                case .ready:
                    self.connected = true
                    Link.receive(on: c) { w in MainActor.assumeIsolated { self.got(w) } }
                    if let t = self.activityToken { self.send(Wire(activityToken: t)) }
                    if let t = self.startToken { self.send(Wire(startToken: t)) }
                case .failed, .waiting: self.disconnect(); self.later()
                case .cancelled: self.connection = nil; self.connected = false; self.later()
                default: break
                }
            }
        }
        c.start(queue: .main)
    }
    func disconnect() {
        retry?.cancel()
        let c = connection
        connection = nil; connected = false
        c?.stateUpdateHandler = nil
        c?.cancel()
    }
    private func later() {
        retry?.cancel()
        retry = Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { self.connect() } }
    }
    private func send(_ w: Wire) { if connected, let c = connection { Link.send(w, on: c) } }

    private func got(_ w: Wire) {
        if let s = w.snapshot { snapshot = s; Task { await show(s.sessions.focus) } }
        if let a = w.acceptedAsk { acks.removeValue(forKey: a)?(true) }
        if let a = w.rejectedAsk { acks.removeValue(forKey: a)?(false) }
    }

    @discardableResult
    func answer(_ ask: String, _ choices: [String], text: String? = nil) async -> Bool {
        sending = ask
        defer { sending = nil }
        if !connected { connect() }
        for _ in 0..<30 where !connected { try? await Task.sleep(for: .milliseconds(150)) }
        guard connected, acks[ask] == nil else { missed = true; return false }
        let ok: Bool = await withCheckedContinuation { k in
            acks[ask] = { k.resume(returning: $0) }
            send(Wire(answer: .init(ask: ask, choices: choices, text: text)))
            Task { try? await Task.sleep(for: .seconds(5)); self.acks.removeValue(forKey: ask)?(false) }
        }
        missed = !ok
        if ok { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        return ok
    }
    func answerFromIsland(ask: String, choice: String) async {
        let ok = await answer(ask, [choice])
        guard var st = activity?.content.state, st.askID == ask else { return }
        st.buttons = []; st.askID = nil; st.askTitle = nil; st.more = !ok
        st.phase = ok ? .working : .asking
        st.line = ok ? "On it" : "Couldn't reach your Mac"
        await activity?.update(.init(state: st, staleDate: nil))
        try? await Task.sleep(for: .milliseconds(800)) // let the Mac's next state land
    }

    // MARK: Live Activity

    private func show(_ s: SessionState?) async {
        guard let s else {
            await activity?.end(nil, dismissalPolicy: .immediate); activity = nil
            activityToken = nil; send(Wire(activityToken: "")); return
        }
        let l = LiveState(s)
        let state = HushAttributes.ContentState(agent: l.agent, avatar: l.avatar, phase: l.phase, title: l.title, line: l.line, beads: l.beads, started: l.started, askID: l.askID, askTitle: l.askTitle, buttons: l.buttons, more: l.more)
        let content = ActivityContent(state: state, staleDate: .now + 20 * 60)
        if let a = activity, a.activityState == .active || a.activityState == .stale { await a.update(content); return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled, UIApplication.shared.applicationState == .active else { return }
        // Without push entitlement this throws; fall back to local updates.
        let attrs = HushAttributes(mac: snapshot?.mac ?? "Mac")
        let a = (try? Activity.request(attributes: attrs, content: content, pushType: .token)) ?? (try? Activity.request(attributes: attrs, content: content))
        if let a { activity = a; follow(a) }
    }
    private func follow(_ a: Activity<HushAttributes>) {
        Task { for await t in a.pushTokenUpdates { self.activityToken = t.hex; self.send(Wire(activityToken: t.hex)) } }
    }
}

extension Data { var hex: String { map { String(format: "%02x", $0) }.joined() } }

enum Vault {
    private static let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "hush", kSecAttrAccount: "pairing"]
    static func load() -> Data? {
        var out: CFTypeRef?
        SecItemCopyMatching(q.merging([kSecReturnData: true]) { $1 } as CFDictionary, &out)
        return out as? Data
    }
    static func save(_ d: Data) {
        clear()
        SecItemAdd(q.merging([kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }
    static func clear() { SecItemDelete(q as CFDictionary) }
}
