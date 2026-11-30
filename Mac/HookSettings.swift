import Foundation

/// Adds and removes Hush's own hooks. Never touches anyone else's, and keeps a backup.
enum HookSettings {
    static let marker = "hush-hook"
    static func cmd(_ agent: String, _ mode: String) -> String {
        "f=\"$HOME/Library/Application Support/Hush/bin/hush-hook\"; [ -x \"$f\" ] || exit 0; exec \"$f\" \(agent) \(mode)"
    }
    static func file(_ a: AgentKind) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(a == .claude ? ".claude/settings.json" : ".codex/hooks.json")
    }

    static func entries(_ a: AgentKind) -> [(String, [String: Any])] {
        func group(_ mode: String, _ extra: [String: Any] = [:], matcher: String? = nil) -> [String: Any] {
            var h: [String: Any] = ["type": "command", "command": cmd(a.rawValue, mode)]
            h.merge(extra) { $1 }
            var g: [String: Any] = ["hooks": [h]]
            if let matcher { g["matcher"] = matcher }
            return g
        }
        if a == .claude {
            return [
                ("UserPromptSubmit", group("event", ["timeout": 5])),
                ("PreToolUse", group("event", ["async": true], matcher: "*")),
                ("PostToolUse", group("event", ["async": true], matcher: "Bash")),
                ("MessageDisplay", group("event", ["async": true])),   // what it says; async, so text is never held up
                ("PermissionRequest", group("ask", ["timeout": 3600], matcher: "*")),
                ("Notification", group("event", ["async": true], matcher: "idle_prompt")),
                ("Stop", group("reply", ["asyncRewake": true, "timeout": 3600])),
                ("SessionEnd", group("event", ["timeout": 2])),
            ]
        }
        return [
            ("UserPromptSubmit", group("event", ["timeout": 5])),
            ("PreToolUse", group("event", ["timeout": 5], matcher: "*")),
            ("PostToolUse", group("event", ["timeout": 5], matcher: "Bash")),
            ("PermissionRequest", group("ask", ["timeout": 180], matcher: "*")),
            ("Stop", group("hold", ["timeout": 90])),
        ]
    }

    static func isOurs(_ group: Any) -> Bool {
        ((group as? [String: Any])?["hooks"] as? [[String: Any]])?.contains { ($0["command"] as? String)?.contains("Hush/bin/" + marker) == true } ?? false
    }
    static func removing(_ root: [String: Any]) -> [String: Any] {
        var root = root
        guard var hooks = root["hooks"] as? [String: Any] else { return root }
        for (event, v) in hooks {
            guard let groups = v as? [Any], groups.contains(where: isOurs) else { continue }
            let rest = groups.filter { !isOurs($0) }
            hooks[event] = rest.isEmpty ? nil : rest
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return root
    }
    static func adding(_ root: [String: Any], _ a: AgentKind) -> [String: Any] {
        var root = removing(root)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for (event, g) in entries(a) { hooks[event] = (hooks[event] as? [Any] ?? []) + [g] }
        root["hooks"] = hooks
        return root
    }

    static func connected(_ a: AgentKind) -> Bool {
        guard let d = try? Data(contentsOf: file(a)) else { return false }
        return String(decoding: d, as: UTF8.self).contains(marker)
    }

    /// Connected by an older Hush, so some hooks are missing.
    static func outdated(_ a: AgentKind) -> Bool {
        guard connected(a), let d = try? Data(contentsOf: file(a)), let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
        let hooks = root["hooks"] as? [String: Any] ?? [:]
        return entries(a).contains { event, _ in !((hooks[event] as? [Any])?.contains(where: isOurs) ?? false) }
    }

    static func set(_ a: AgentKind, on: Bool) throws {
        let url = file(a).resolvingSymlinksInPath()
        var root: [String: Any] = [:]
        if let d = try? Data(contentsOf: url) {
            // If we can't understand the file, leave it alone.
            guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
            root = o
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
            // Settings can hold secrets, so the copy is readable by you alone.
            let copy = url.appendingPathExtension("hush-backup-\(f.string(from: .now))")
            guard FileManager.default.createFile(atPath: copy.path, contents: d, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        }
        root = on ? adding(root, a) : removing(root)
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let mode = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]) ?? 0o600
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try out.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }
}
