import AppKit
import SwiftUI

@MainActor final class Store: ObservableObject {
    @Published private(set) var sessions: [SessionState] = []
    /// Ask id that just arrived and wants a moment of attention.
    @Published private(set) var fresh: String?

    /// The terminal that's busiest right now; changes hands gently.
    private var front: String?
    private var frontSince = Date.distantPast
    var focus: SessionState? {
        if let a = sessions.focus, a.phase == .asking { return a }
        if let f = sessions.first(where: { $0.id == front && $0.phase == .working }) { return f }
        return sessions.focus
    }
    private func active(_ id: String) {
        guard front != id, Date().timeIntervalSince(frontSince) > 4 || base[front ?? ""]?.phase != .working else { return }
        front = id; frontSince = .now
    }

    /// Fresh code worth a quick look: shows briefly under the notch, then tucks away.
    struct Peek: Equatable { var session: String; var snippet: Snippet; var id: Int }
    @Published private(set) var peek: Peek?
    private var peeks = 0
    private func show(_ s: Snippet, _ id: String) {
        guard Prefs.shared.code, Prefs.shared.peek else { return }
        peeks += 1
        let n = peeks
        peek = Peek(session: id, snippet: s, id: n)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in if self?.peek?.id == n { self?.peek = nil } }
    }

    /// Something it just said, like "All 386 pass, pushing next": stays long enough to be read.
    struct Note: Equatable { var session: String; var id: Int }
    @Published private(set) var note: Note?
    private var spoken: [String: (message: String, parts: [Int: String])] = [:]
    private var turns: [String: String] = [:]
    private var ended: [String: (turn: String?, at: Date)] = [:]

    private func said(_ id: String, _ p: [String: Any]) {
        // Helpers talk to their agent, not to you.
        guard Prefs.shared.notes, p["agent_id"] == nil, base[id] != nil,
              let message = p["message_id"] as? String, let delta = p["delta"] as? String else { return }
        let turn = p["turn_id"] as? String
        if base[id]?.phase == .done {
            // Woken by its own background work, or just the tail of what it already finished saying?
            if let e = ended[id], e.turn == turn || Date().timeIntervalSince(e.at) < 2 { return }
            release(session: id)
            base[id]?.phase = .working
            base[id]?.line = "Thinking"
            base[id]?.tool = nil
            doing(id, .thinking)
        }
        turns[id] = turn
        // Hooks run side by side, so pieces of one message can arrive out of order.
        if spoken[id]?.message != message { spoken[id] = (message, [:]) }
        spoken[id]?.parts[p["index"] as? Int ?? 0] = String(delta.prefix(4000))
        let whole = (spoken[id]?.parts ?? [:]).sorted { $0.key < $1.key }.map(\.value).joined()
        guard let text = Phrase.note(whole), text != base[id]?.note else { return }
        base[id]?.note = text
        peeks += 1
        let n = peeks
        note = Note(session: id, id: n)
        DispatchQueue.main.asyncAfter(deadline: .now() + min(14, 4 + Double(text.count) / 22)) { [weak self] in if self?.note?.id == n { self?.note = nil } }
    }
    private func hush(_ id: String) {
        base[id]?.note = nil
        spoken[id] = nil
        if note?.session == id { note = nil }
    }

    private struct Waiting {
        var ask: Ask
        var session: String
        var agent: AgentKind
        var responder: Responder
        var tool = ""
        var input: [String: Any] = [:]
        var suggestions: [[String: Any]] = []
        var answers: [String: String] = [:]
        var step = 0
        var born = Date()
        var waking = true      // async reply (Claude) vs held reply (Codex)
    }
    private var waiting: [Waiting] = []
    private var base: [String: SessionState] = [:]
    private var touched: [String: Date] = [:]
    private var cwds: [String: String] = [:]
    private var hosts: [String: String] = [:]
    private var edited: [String: Set<String>] = [:]
    private var faces: [String: Avatar] = [:]
    private var counter = 0
    private let run = String(UUID().uuidString.prefix(8))

    init() {
        let t = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.prune() }
        }
        t.tolerance = 30
    }

    // MARK: Incoming

    func handle(_ call: HookCall) {
        let p = call.payload
        guard let sid = p["session_id"] as? String else { call.responder?.release(); return }
        #if DEBUG
        if let only = ProcessInfo.processInfo.environment["HUSH_ONLY"], !sid.hasPrefix(only) { call.responder?.release(); return }
        #endif
        let id = "\(call.agent.rawValue):\(sid)"
        let cwd = p["cwd"] as? String ?? ""
        let event = p["hook_event_name"] as? String ?? ""
        touched[id] = .now
        if !cwd.isEmpty, cwds[id] == nil { cwds[id] = cwd }
        if let h = call.host { hosts[id] = h }

        switch event {
        case "UserPromptSubmit":
            release(session: id)
            let prompt = p["prompt"] as? String ?? ""
            guard !prompt.hasPrefix("<") else { break }
            begin(id, call.agent, cwd, title: Phrase.cap(Phrase.clip(Phrase.plain(prompt), 34)))
            if prompt.count > 24 {
                let mine = base[id]?.started
                Task { if let t = await Namer.title(prompt), self.base[id]?.started == mine { self.base[id]?.title = t; self.publish() } }
            }
        case "PreToolUse":
            if base[id] == nil { begin(id, call.agent, cwd, title: project(cwd)) }
            let input = p["tool_input"] as? [String: Any] ?? [:]
            let tool = p["tool_name"] as? String ?? ""
            let (bead, line) = Phrase.activity(tool: tool, input: input)
            if base[id]?.phase == .done { release(session: id) }
            base[id]?.phase = .working
            var mark = Tools.mark(tool: tool, input: input)
            if mark == nil, bead == .shape || (bead == .look && Phrase.path(input) != nil) {
                mark = Tools.editor(host: hosts[id], file: Phrase.path(input), running: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)))
            }
            base[id]?.tool = mark
            base[id]?.line = mark.flatMap { Tools.line(tool, $0) } ?? line
            doing(id, Self.doing(bead, line))
            active(id)
            if let f = Phrase.path(input), bead == .shape || bead == .look { base[id]?.page = Phrase.clip(((f as NSString).lastPathComponent as NSString).deletingPathExtension, 22) }
            if let s = Phrase.snippet(tool: tool, input: input, cwd: cwd) { base[id]?.snippet = s; show(s, id) }
            base[id]?.beads.append(bead)
            if let n = base[id]?.beads.count, n > 12 { base[id]?.beads.removeFirst(n - 12) }
            if bead == .shape, let f = Phrase.path(input) { edited[id, default: []].insert(f); let n = edited[id]!.count; base[id]?.files = n }
        case "PostToolUse":
            guard base[id] != nil, let tool = p["tool_name"] as? String else { break }
            let input = p["tool_input"] as? [String: Any] ?? [:], c = Phrase.command(input)
            let out = Phrase.output(p["tool_response"], command: c)
            if var s = Phrase.snippet(tool: tool, input: input, cwd: cwd), !out.isEmpty {
                s.lines += out
                base[id]?.snippet = s
                show(s, id)
            }
        case "MessageDisplay":
            said(id, p)
        case "PermissionRequest":
            guard let r = call.responder else { break }
            if base[id] == nil { begin(id, call.agent, cwd, title: project(cwd)) }
            permission(id, call, cwd, r)
        case "Stop":
            let msg = p["last_assistant_message"] as? String ?? ""
            // Claude reports background work that will wake it again; that isn't "done".
            release(session: id)
            guard base[id] != nil else { call.responder?.release(); return }
            ended[id] = (turns[id], .now)
            hush(id)
            finish(id, call, msg)
        case "Notification":
            if base[id]?.phase == .working { base[id]?.phase = .done; base[id]?.line = "Waiting for you" }
        case "SessionEnd":
            release(session: id); hush(id); base[id] = nil; turns[id] = nil; ended[id] = nil; edited[id] = nil; touched[id] = nil; acts[id] = nil; cwds[id] = nil; hosts[id] = nil
        default:
            call.responder?.release()
        }
        publish()
    }

    private static func doing(_ b: Bead, _ line: String) -> Doing {
        switch b {
        case .look: return line == "Planning the steps" ? .thinking : .reading
        case .shape: return .writing
        case .run: return line == "Checking it works" ? .testing : .running
        case .web: return .web
        case .help: return .helping
        case .ship: return .shipping
        }
    }
    private var acts: [String: Int] = [:]
    private func doing(_ id: String, _ d: Doing) {
        base[id]?.doing = d
        acts[id, default: 0] += 1
        // Reading and writing are over in a moment; after that it's thinking about what's next.
        guard d == .reading || d == .writing else { return }
        let n = acts[id]
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.acts[id] == n, self.base[id]?.phase == .working else { return }
            self.base[id]?.doing = .thinking
            self.base[id]?.tool = nil
            self.base[id]?.line = "Thinking"
            self.publish()
        }
    }

    private func project(_ cwd: String) -> String {
        cwd == NSHomeDirectory() || cwd.isEmpty ? "Home" : Phrase.clip((cwd as NSString).lastPathComponent, 22)
    }

    private func begin(_ id: String, _ a: AgentKind, _ cwd: String, title: String) {
        edited[id] = []
        hush(id)
        base[id] = SessionState(id: id, agent: a, project: project(cwd), title: title.isEmpty ? project(cwd) : title, line: "Thinking",
                                phase: .working, beads: [], files: 0, started: Date().timeIntervalSince1970)
        acts[id, default: 0] += 1
        base[id]?.doing = .thinking
        let face = avatar(for: id, a), app = hosts[id].flatMap(Self.appName)
        base[id]?.avatar = face
        base[id]?.app = app
    }

    // MARK: Characters and places

    /// Your choice for this project if you made one; otherwise the agent's own, in a colour nobody else is wearing.
    private func avatar(for id: String, _ a: AgentKind) -> Avatar {
        if let kept = base[id]?.avatar ?? faces[id] { return kept }
        var v = Avatar.standard(a)
        if let d = UserDefaults.standard.data(forKey: faceKey(id)), let mine = try? JSONDecoder().decode(Avatar.self, from: d) { v = mine }
        let taken = Set(base.filter { $0.key != id }.values.compactMap(\.avatar))
        for _ in 0..<Avatar.hues where taken.contains(v) { v.hue = (v.hue + 1) % Avatar.hues }
        faces[id] = v
        return v
    }
    private func faceKey(_ id: String) -> String { "face:\(id.prefix { $0 != ":" }):\(cwds[id] ?? "")" }
    func choose(_ v: Avatar, for id: String) {
        faces[id] = v
        base[id]?.avatar = v
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: faceKey(id)) }
        publish()
    }
    static func appName(_ bundle: String) -> String? {
        if bundle.hasPrefix("com.microsoft.VSCode") { return "VS Code" }
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        return Phrase.clip(u.deletingPathExtension().lastPathComponent, 18)
    }
    /// Brings that agent's window forward.
    func reveal(_ id: String) {
        guard let h = hosts[id], let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: h) else { return }
        let c = NSWorkspace.OpenConfiguration()
        // Editors open the exact project window; other apps just come forward.
        let editor = h.hasPrefix("com.microsoft.VSCode") || h.hasPrefix("com.todesktop.") || h == "dev.zed.Zed"
        if editor, let dir = cwds[id] { NSWorkspace.shared.open([URL(fileURLWithPath: dir)], withApplicationAt: app, configuration: c) }
        else { NSWorkspace.shared.openApplication(at: app, configuration: c) }
    }
    func canReveal(_ id: String) -> Bool { hosts[id] != nil }

    private func nextID() -> String { counter += 1; return "\(run)-\(counter)" }

    private func permission(_ id: String, _ call: HookCall, _ cwd: String, _ r: Responder) {
        let tool = call.payload["tool_name"] as? String ?? ""
        let input = call.payload["tool_input"] as? [String: Any] ?? [:]
        var w = Waiting(ask: Ask(id: nextID(), kind: .permission, title: "", choices: []), session: id, agent: call.agent, responder: r, tool: tool, input: input)
        if tool == "AskUserQuestion", call.agent == .claude {
            guard question(&w) else { r.release(); return }
        } else if tool == "ExitPlanMode", call.agent == .claude {
            w.ask.kind = .plan
            w.ask.title = "The plan is ready"
            w.ask.detail = (input["plan"] as? String).map(Phrase.visible)
            w.ask.risk = .unsure
            w.ask.choices = [.init(id: "allow", label: "Start building", weight: .primary), .init(id: "deny", label: "Keep planning")]
        } else {
            let read = Phrase.approval(tool: tool, input: input, cwd: cwd)
            w.ask.title = read.title; w.ask.detail = read.detail.map(Phrase.visible); w.ask.risk = read.risk
            w.ask.choices = [.init(id: "allow", label: "Yes, allow", weight: .primary), .init(id: "deny", label: "No")]
            if call.agent == .claude, read.risk == .calm {
                w.suggestions = (call.payload["permission_suggestions"] as? [[String: Any]] ?? [])
                    .filter { $0["type"] as? String == "addRules" && $0["behavior"] as? String == "allow" && ["session", "localSettings"].contains($0["destination"] as? String ?? "") }
                // "Always" never grants more than the details show.
                let rules = w.suggestions.flatMap { $0["rules"] as? [[String: Any]] ?? [] }
                    .map { "\($0["toolName"] ?? "")(\($0["ruleContent"] ?? "anything"))" }
                if !rules.isEmpty { w.ask.detail = (w.ask.detail ?? "") + "\n\nAlways would allow: " + rules.joined(separator: ", ") }
                if !w.suggestions.isEmpty { w.ask.choices.insert(.init(id: "always", label: "Always", weight: .quiet), at: 1) }
            }
        }
        add(w)
    }

    private func question(_ w: inout Waiting) -> Bool {
        guard let qs = w.input["questions"] as? [[String: Any]], w.step < qs.count,
              let text = qs[w.step]["question"] as? String,
              let opts = qs[w.step]["options"] as? [[String: Any]] else { return false }
        let labels = opts.compactMap { $0["label"] as? String }
        guard !labels.isEmpty, labels.count == opts.count else { return false }
        w.ask = Ask(id: nextID(), kind: .question, title: Phrase.clip(text, 110), detail: nil, choices:
            labels.enumerated().map { .init(id: "o\($0.offset)", label: $0.element, weight: $0.offset == 0 ? .primary : .plain) },
            multi: qs[w.step]["multiSelect"] as? Bool ?? false)
        return true
    }

    private func finish(_ id: String, _ call: HookCall, _ msg: String) {
        base[id]?.phase = .done
        base[id]?.line = Phrase.headline(msg)
        let started = base[id]?.started
        Task {
            if msg.count > 60, let h = await Namer.wrap(msg), self.base[id]?.phase == .done, self.base[id]?.started == started {
                self.base[id]?.line = h; self.publish()
            }
        }
        guard let r = call.responder else { return }
        if call.mode == "hold", !Prefs.shared.codexHold { r.release(); return }
        let here = cwds[id] ?? "", canDeploy = Phrase.deployable(here)
        let labels = Phrase.replies(suggested: Phrase.suggestions(msg), saved: Prefs.shared.replies.filter { canDeploy || !Phrase.deploys($0) })
        let place = project(here)
        let ask = Ask(id: nextID(), kind: .reply, title: base[id]?.line ?? "Done", choices:
            labels.enumerated().map { i, l in
                // Anything weighty names its project, so it can't land in the wrong one.
                let heavy = Phrase.weighty(l) && l != "Not yet"
                return Choice(id: "r\(i)", label: heavy ? "\(l) · \(place)" : l, weight: .plain, hold: heavy ? true : nil)
            })
        add(Waiting(ask: ask, session: id, agent: call.agent, responder: r, waking: call.mode == "reply"))
        if call.mode == "hold" {
            // Codex can't be woken later, so it waits a short moment for a reply.
            let seconds: Double = Phrase.suggestions(msg).isEmpty ? 20 : 60
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.drop(ask.id) }
        }
    }

    private func add(_ w: Waiting) {
        let askID = w.ask.id
        w.responder.onGone = { [weak self] in MainActor.assumeIsolated { self?.gone(w.responder) } }
        waiting.append(w)
        announce(askID, w.ask.kind)
    }
    private func announce(_ id: String, _ kind: AskKind) {
        fresh = id
        if Prefs.shared.sound { NSSound(named: kind == .reply ? "Glass" : "Tink")?.play() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (kind == .reply ? 9 : 60 * 60)) { [weak self] in if self?.fresh == id { self?.fresh = nil } }
    }

    // MARK: Outgoing

    /// True when the answer really reached the agent.
    @discardableResult
    func answer(_ askID: String, choices ids: [String], text: String? = nil) -> Bool {
        guard let i = waiting.firstIndex(where: { $0.ask.id == askID }) else { return false }
        var w = waiting[i]
        // A card that just slid under your pointer can't be answered by accident.
        guard Date().timeIntervalSince(w.born) > 0.5, ids.allSatisfy({ c in w.ask.choices.contains { $0.id == c } }) else { return false }
        let labels = ids.compactMap { c in w.ask.choices.first { $0.id == c }?.label }
        let typed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !labels.isEmpty || !typed.isEmpty else { return false }
        var ok = true

        switch w.ask.kind {
        case .question:
            let qs = w.input["questions"] as? [[String: Any]] ?? []
            guard w.step < qs.count, let q = qs[w.step]["question"] as? String else { return false }
            w.answers[q] = typed.isEmpty ? labels.joined(separator: ", ") : typed
            w.step += 1
            if w.step < qs.count {
                guard question(&w) else { drop(askID); return false }
                w.born = .now
                waiting[i] = w
                announce(w.ask.id, .question)
                publish()
                return true
            }
            var updated = w.input
            updated["answers"] = w.answers
            ok = w.responder.answer(out: decision(["behavior": "allow", "updatedInput": updated]))
        case .permission, .plan:
            switch ids.first {
            case "allow":
                // Both of these tools need their input echoed back to count as approved.
                ok = w.responder.answer(out: decision(w.ask.kind == .plan ? ["behavior": "allow", "updatedInput": w.input] : ["behavior": "allow"]))
            case "always": ok = w.responder.answer(out: decision(["behavior": "allow", "updatedPermissions": w.suggestions]))
            case "deny":
                let why = typed.isEmpty ? (w.ask.kind == .plan ? "The user wants to keep planning." : "The user said no.") : typed
                ok = w.responder.answer(out: decision(["behavior": "deny", "message": why]))
            default: return false
            }
        case .reply:
            let say = typed.isEmpty ? labels[0] : typed
            if w.waking {
                ok = w.responder.answer(err: "A reply was chosen in Hush, the user's notch companion app, for the project at \(cwds[w.session] ?? "this folder"): \"\(say)\". If acting on it would be hard to undo, or it doesn't fit this project, check with the user first.", code: 2)
            } else {
                let d = try? JSONSerialization.data(withJSONObject: ["decision": "block", "reason": say])
                ok = w.responder.answer(out: String(decoding: d ?? Data(), as: UTF8.self))
            }
            if ok {
                base[w.session]?.phase = .working
                base[w.session]?.title = Phrase.cap(Phrase.clip(say, 34))
                base[w.session]?.line = "Thinking"
                base[w.session]?.beads = []
                base[w.session]?.snippet = nil
                hush(w.session)
                base[w.session]?.doing = .thinking
                base[w.session]?.tool = nil
                base[w.session]?.started = Date().timeIntervalSince1970
            }
        }
        touched[w.session] = .now
        waiting.removeAll { $0.ask.id == askID }
        publish()
        return ok
    }

    private func decision(_ d: [String: Any]) -> String {
        let o: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]]
        return String(decoding: (try? JSONSerialization.data(withJSONObject: o)) ?? Data(), as: UTF8.self)
    }

    /// Let it go: the agent asks in its own window instead.
    func drop(_ askID: String) {
        waiting.filter { $0.ask.id == askID }.forEach { $0.responder.release() }
        waiting.removeAll { $0.ask.id == askID }
        publish()
    }
    private func gone(_ r: Responder) { waiting.removeAll { $0.responder === r }; publish() }
    private func release(session id: String) {
        // A new turn ends old replies; approvals of parallel helpers stay.
        let old = waiting.filter { $0.session == id && $0.ask.kind == .reply }
        waiting.removeAll { $0.session == id && $0.ask.kind == .reply }
        old.forEach { $0.responder.release() }
    }
    func dismiss(session id: String) {
        waiting.filter { $0.session == id }.forEach { $0.responder.release() }
        waiting.removeAll { $0.session == id }
        hush(id)
        base[id] = nil
        publish()
    }
    private func prune() {
        for (id, s) in base where !waiting.contains(where: { $0.session == id && $0.ask.kind != .reply }) {
            let age = Date().timeIntervalSince(touched[id] ?? .distantPast)
            if age > (s.phase == .done ? 15 * 60 : 45 * 60) { dismiss(session: id) }
        }
    }

    private func publish() {
        let next = base.values.map { s -> SessionState in
            var s = s
            let mine = waiting.filter { $0.session == s.id }
            s.ask = (mine.first { $0.ask.kind != .reply } ?? mine.first)?.ask
            if let a = s.ask, a.kind != .reply { s.phase = .asking }
            return s
        }.sorted { $0.started > $1.started }
        if next != sessions { sessions = next }
        if let f = fresh, !waiting.contains(where: { $0.ask.id == f }) { fresh = nil }
    }
}
