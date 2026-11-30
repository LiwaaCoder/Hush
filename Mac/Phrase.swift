import Foundation

/// Turns tools and commands into gentle, plain words. Everything about approvals is
/// deterministic: an agent never gets to write the label on its own permission request.
enum Phrase {
    typealias Dict = [String: Any]

    static func clip(_ s: String, _ n: Int) -> String {
        let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if t.count <= n { return t }
        let cut = t.prefix(n)
        let words = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)
        return words.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-")) + "…"
    }

    static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?m)^\\s*(#+|[-*>]|\\d+\\.)\\s+", with: "", options: .regularExpression)
        return t.replacingOccurrences(of: "[*`_]{1,3}", with: "", options: .regularExpression)
    }

    static func matches(_ s: String, _ re: String) -> Bool { s.range(of: re, options: [.regularExpression, .caseInsensitive]) != nil }

    /// "CheckoutView.swift" → "checkout view"
    static func fileName(_ path: String) -> String {
        let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let spaced = stem.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: "[-_.]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).lowercased()
        return spaced.isEmpty ? "a file" : clip(spaced, 24)
    }

    static func path(_ i: Dict) -> String? { (i["file_path"] ?? i["notebook_path"] ?? i["path"]) as? String }

    static func command(_ i: Dict) -> String {
        if let s = (i["command"] ?? i["cmd"]) as? String { return s }
        if let a = (i["command"] ?? i["cmd"]) as? [String] { return a.joined(separator: " ") }
        return ""
    }

    static func activity(tool: String, input: Dict) -> (Bead, String) {
        switch tool {
        case "Read", "Grep", "Glob", "LS", "NotebookRead", "ToolSearch", "LSP": return (.look, "Looking around")
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return (.shape, "Shaping \(path(input).map(fileName) ?? "a file")")
        case "apply_patch": return (.shape, "Shaping the code")
        case "WebSearch", "web_search":
            let q = input["query"] as? String ?? ""
            return (.web, q.isEmpty ? "Searching the web" : "Looking up \(clip(plain(q), 34))")
        case "WebFetch":
            return (.web, site(input).map { "Reading \($0)" } ?? "Reading a page")
        case "Agent", "Task": return (.help, "Called in a helper")
        case "TodoWrite", "TaskCreate", "TaskUpdate", "update_plan": return (.look, "Planning the steps")
        case "AskUserQuestion", "ExitPlanMode": return (.look, "Has something to ask")
        case "Bash", "shell", "exec_command", "unified_exec", "local_shell": return shell(command(input))
        default:
            if tool.hasPrefix("mcp__") {
                let parts = tool.components(separatedBy: "__")
                return (.help, "Using \(clip((parts.count > 1 ? parts[1] : "a tool").replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression), 20))")
            }
            return (.run, "Working on it")
        }
    }

    private static func shell(_ c: String) -> (Bead, String) {
        let table: [(String, Bead, String)] = [
            (deployRE, .ship, "Deploying"),
            ("\\bgit\\s+push\\b", .ship, "Sharing to git"),
            ("\\bgh\\s+pr\\s+create\\b", .ship, "Opening a pull request"),
            ("\\bgit\\s+(commit|add)\\b", .run, "Saving progress"),
            ("\\b(jest|vitest|pytest|playwright|xctest)\\b|\\b(npm|pnpm|yarn|bun|go|cargo|swift|dotnet)\\s+(run\\s+)?test\\b|xcodebuild.*\\btest\\b", .run, "Checking it works"),
            ("\\b(npm|pnpm|yarn|bun)\\s+(i|ci|install|add)\\b|\\b(pip3?|brew|cargo|gem|pod)\\s+(install|add)\\b", .run, "Fetching packages"),
            ("\\b(build|tsc|xcodebuild|make|webpack|vite)\\b", .run, "Putting it together"),
            ("\\b(lint|eslint|prettier|format)\\b", .run, "Tidying up"),
            ("^\\s*(cat|ls|grep|rg|find|sed -n|head|tail|git (status|log|diff|show)|pwd|wc)\\b", .look, "Looking around"),
        ]
        for (re, b, t) in table where matches(c, re) { return (b, t) }
        return (.run, "Working in the terminal")
    }

    // MARK: Approvals

    static let deployRE = "\\b(vercel|netlify|wrangler|fly|flyctl|firebase|railway|supabase|serverless|eas|heroku)\\b.*\\b(deploy|up|push|publish|submit|--prod)\\b|\\bvercel\\s*(--prod)?\\s*$|\\b(npm|pnpm|yarn|bun)\\s+(run\\s+)?\\S*deploy|\\bdeploy(\\.sh)?\\b|\\bkubectl\\s+(apply|delete|rollout)|\\bterraform\\s+(apply|destroy)|\\bdocker\\s+push|\\b(npm|pnpm|yarn|cargo)\\s+publish"
    static let dangerRE = "\\brm\\s|\\brmdir\\b|\\bunlink\\b|-delete\\b|\\bsudo\\b|\\bdd\\s+if|\\bmkfs|\\bdiskutil\\b|\\bchmod\\b|\\bchown\\b|\\bkill(all)?\\b|\\bpkill\\b|\\bgit\\s+(reset|clean|checkout\\s+(--|\\.)|restore|rebase|branch\\s+-D|stash\\s+(drop|clear)|filter)|push\\b.*(--force|-f\\b|--delete|\\+)|\\b(drop|truncate)\\s+(table|database|schema)\\b|\\bdelete\\s+from\\b|\\b(ba|z)?sh\\s+-c\\b|\\|\\s*(sudo\\s+)?(ba|z)?sh\\b|\\beval\\b|\\bmv\\s|\\b(security|launchctl|crontab|osascript|defaults\\s+write)\\b|\\.ssh\\b|\\.env\\b|\\b(scp|rsync|nc|ncat)\\b|\\bgh\\s+(repo\\s+delete|pr\\s+merge|release)"

    struct Reading { var title: String; var detail: String?; var risk: Risk }

    static func approval(tool: String, input: Dict, cwd: String) -> Reading {
        switch tool {
        case "Bash", "shell", "exec_command", "unified_exec", "local_shell":
            return bash(command(input))
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "Read":
            guard let p = path(input) else { return .init(title: tool == "Read" ? "Read a file" : "Change a file", detail: json(input), risk: .unsure) }
            let verb = tool == "Read" ? "Read" : tool == "Write" ? "Write" : "Edit"
            let calm = inside(p, cwd) && !sensitive(p)
            return .init(title: "\(verb) \(fileName(p))", detail: p, risk: calm ? .calm : .unsure)
        case "WebFetch":
            let u = input["url"] as? String ?? ""
            return .init(title: "Open a web page", detail: u, risk: .unsure)
        case "WebSearch": return .init(title: "Search the web", detail: input["query"] as? String, risk: .calm)
        case "apply_patch": return .init(title: "Change some files", detail: command(input).isEmpty ? json(input) : command(input), risk: .unsure)
        default:
            let nice = tool.components(separatedBy: "__").suffix(2).joined(separator: " · ").replacingOccurrences(of: "_", with: " ")
            return .init(title: "Use \(clip(nice, 30))", detail: json(input), risk: .unsure)
        }
    }

    private static func bash(_ raw: String) -> Reading {
        let c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if matches(c, "\\brm\\s|\\brmdir\\b|-delete\\b|\\bunlink\\b") { return .init(title: "Delete files", detail: c, risk: .risky) }
        if matches(c, "\\bgit\\s+push\\b.*(--force|\\s-f\\b|--delete|\\s\\+)") { return .init(title: "Overwrite the shared branch", detail: c, risk: .risky) }
        if matches(c, deployRE) { return .init(title: "Deploy", detail: c, risk: .risky) }
        if matches(c, dangerRE) { return .init(title: "Run something sensitive", detail: c, risk: .risky) }
        // More than one thing in a line can hide anything, so it's never "calm".
        if c.rangeOfCharacter(from: CharacterSet(charactersIn: ";&|`$<>\n\r(){}\\")) != nil {
            return .init(title: "Run a few commands", detail: c, risk: .unsure)
        }
        // Calm means a known command with plain arguments: no unusual flags, nothing outside the project.
        let args = "( (-q|-v|-x|-a|-A|-u|-p|--run|--coverage|--silent|--quiet|--verbose|--stat|--oneline|--short|--staged|\\.|(?!/)(?!\\.\\.)(?!.*\\.\\./)[A-Za-z0-9_.@][A-Za-z0-9_./:@-]*))*$"
        if matches(c, "^(npm|pnpm|yarn|bun) (run )?(test|lint|typecheck|build)" + args) { return .init(title: matches(c, "^\\w+ (run )?test") ? "Run the tests" : matches(c, "^\\w+ (run )?build") ? "Build the project" : "Check the code", detail: c, risk: .calm) }
        if matches(c, "^(pytest|jest|vitest|go test|cargo (test|build|check)|swift (test|build)|npx (jest|vitest|tsc))" + args) { return .init(title: matches(c, "^(pytest|jest|vitest|\\w+ (test|jest|vitest))") ? "Run the tests" : "Build the project", detail: c, risk: .calm) }
        if matches(c, "^git (status|log|diff|show)" + args) { return .init(title: "Look at git history", detail: c, risk: .calm) }
        if matches(c, "^git add" + args) { return .init(title: "Gather changes for git", detail: c, risk: .calm) }
        if matches(c, "^git commit( -a)? (-m|-am) (\"[^\"]*\"|'[^']*')$") { return .init(title: "Save progress to git", detail: c, risk: .calm) }
        if matches(c, "^git commit\\b") { return .init(title: "Save progress to git", detail: c, risk: .unsure) }
        if matches(c, "^git push\\b") { return .init(title: "Share to git", detail: c, risk: .unsure) }
        if matches(c, "^gh pr create") { return .init(title: "Open a pull request", detail: c, risk: .unsure) }
        if matches(c, "\\b(install|add|npx|npm i)\\b") { return .init(title: "Fetch packages", detail: c, risk: .unsure) }
        if matches(c, "\\b(curl|wget)\\b") { return .init(title: "Reach the internet", detail: c, risk: .unsure) }
        return .init(title: "Run a command", detail: c, risk: .unsure)
    }

    static func inside(_ p: String, _ cwd: String) -> Bool {
        guard !cwd.isEmpty, cwd != "/", cwd != NSHomeDirectory() else { return false }
        let full = p.hasPrefix("/") ? p : cwd + "/" + p
        // resolve symlinks of the parent too, since the file may not exist yet
        let u = URL(fileURLWithPath: full).standardizedFileURL
        let parent = u.deletingLastPathComponent().resolvingSymlinksInPath().path
        let resolved = URL(fileURLWithPath: parent + "/" + u.lastPathComponent).resolvingSymlinksInPath().path
        let root = URL(fileURLWithPath: cwd).resolvingSymlinksInPath().path
        return resolved.hasPrefix(root + "/")
    }
    static func sensitive(_ p: String) -> Bool {
        matches(p, "(^|/)\\.(env|ssh|git|claude|codex|github|vscode|husky|zshrc|bash|npmrc|aws|mcp)|\\.(pem|p8|key|sh|command)$|(^|/)(package\\.json|Makefile|CLAUDE\\.md|AGENTS\\.md)$|secret|credential")
    }
    /// Shows hidden control and text-direction characters instead of letting them disguise a command.
    static func visible(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            let bidi = (0x202A...0x202E).contains(u.value) || (0x2066...0x2069).contains(u.value) || [0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x2060, 0xFEFF, 0x061C].contains(u.value)
            if bidi || (u.properties.generalCategory == .control && u != "\n" && u != "\t") || (0xE0000...0xE007F).contains(u.value) { out += "⟨U+" + String(u.value, radix: 16, uppercase: true) + "⟩" }
            else { out.unicodeScalars.append(u) }
        }
        return out
    }
    static func json(_ i: Dict) -> String? {
        guard !i.isEmpty, let d = try? JSONSerialization.data(withJSONObject: i, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(decoding: d.prefix(4000), as: UTF8.self)
    }

    /// Just the site's name: no query strings, which can carry private things.
    static func site(_ i: Dict) -> String? {
        guard let u = i["url"] as? String, let h = URLComponents(string: u)?.host, !h.isEmpty else { return nil }
        return clip(h.hasPrefix("www.") ? String(h.dropFirst(4)) : h, 30)
    }

    // MARK: Snippets

    static func snippet(tool: String, input: Dict, cwd: String) -> Snippet? {
        var new = "", old = "", name = ""
        switch tool {
        case "Edit": new = input["new_string"] as? String ?? ""; old = input["old_string"] as? String ?? ""
        case "Write": new = input["content"] as? String ?? ""
        case "MultiEdit":
            let e = input["edits"] as? [Dict] ?? []
            new = e.compactMap { $0["new_string"] as? String }.joined(separator: "\n"); old = e.compactMap { $0["old_string"] as? String }.joined(separator: "\n")
        case "apply_patch":
            let body = (command(input).isEmpty ? input["input"] as? String ?? "" : command(input)).components(separatedBy: "\n")
            new = body.filter { $0.hasPrefix("+") && !$0.hasPrefix("+++") }.map { String($0.dropFirst()) }.joined(separator: "\n")
            old = body.filter { $0.hasPrefix("-") && !$0.hasPrefix("---") }.map { String($0.dropFirst()) }.joined(separator: "\n")
            let files = body.compactMap { l in l.range(of: "^\\*\\*\\* (Add|Update) File: ", options: .regularExpression).map { String(l[$0.upperBound...]) } }
            if files.contains(where: sensitive) { return nil }
            name = files.first.map { ($0 as NSString).lastPathComponent } ?? "patch"
        case "Bash", "shell", "exec_command", "unified_exec", "local_shell":
            let c = command(input).components(separatedBy: "\n").first ?? ""
            return c.isEmpty || secret(c) ? nil : Snippet(name: "Terminal", lines: [CodeLine(text: clipCode(c), kind: .command)], added: 0, removed: 0)
        case "WebSearch", "web_search":
            guard let q = input["query"] as? String, !q.isEmpty, !secret(q) else { return nil }
            return Snippet(name: "Searching", lines: [CodeLine(text: clipCode(visible(q)), kind: .search)], added: 0, removed: 0)
        case "WebFetch":
            guard let h = site(input) else { return nil }
            let page = (input["url"] as? String).flatMap { URLComponents(string: $0)?.path } ?? ""
            return Snippet(name: "Reading", lines: [CodeLine(text: clipCode(h + (page == "/" ? "" : page)), kind: .search)], added: 0, removed: 0)
        default: return nil
        }
        if let p = path(input) {
            if sensitive(p) { return nil }
            name = (p as NSString).lastPathComponent
        }
        let before = Set(old.components(separatedBy: "\n")), after = Set(new.components(separatedBy: "\n"))
        func real(_ l: String) -> Bool { !l.trimmingCharacters(in: .whitespaces).isEmpty }
        let fresh = new.components(separatedBy: "\n").filter { real($0) && !before.contains($0) }
        let gone = old.isEmpty ? [] : old.components(separatedBy: "\n").filter { real($0) && !after.contains($0) }
        func tidy(_ l: [String], _ n: Int) -> [String] { l.filter { !secret($0) }.prefix(n).map { visible($0.replacingOccurrences(of: "\t", with: "  ")) } }
        let adds = tidy(fresh, 24), cuts = tidy(gone, 2)
        guard !adds.isEmpty || !cuts.isEmpty else { return nil }
        let indent = (adds + cuts).map { $0.prefix { $0 == " " }.count }.min() ?? 0
        func line(_ t: String, _ k: CodeLine.Kind) -> CodeLine { CodeLine(text: clipCode(String(t.dropFirst(indent))), kind: k) }
        return Snippet(name: name, lines: cuts.map { line($0, .remove) } + adds.map { line($0, .add) }, added: fresh.count, removed: gone.count)
    }

    /// The end of what a command really printed.
    static func output(_ response: Any?, command c: String) -> [CodeLine] {
        guard !secret(c), !matches(c, "\\b(env|printenv|set|export|security|cat|less|head|tail|bat)\\b.*(\\.env|secret|credential|\\.pem|\\.p8|\\.ssh|key)|^\\s*(env|printenv)\\b") else { return [] }
        var text = response as? String ?? ""
        if let r = response as? Dict { text = [r["stdout"], r["stderr"], r["output"]].compactMap { $0 as? String }.filter { !$0.isEmpty }.joined(separator: "\n") }
        let plainText = text.suffix(6000).replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        return plainText.components(separatedBy: CharacterSet(charactersIn: "\n\r")).map { $0.replacingOccurrences(of: "\t", with: "  ") }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !secret($0) }.suffix(8).map { CodeLine(text: clipCode(visible($0)), kind: .output) }
    }
    static func clipCode(_ s: String) -> String { s.count > 52 ? String(s.prefix(51)) + "…" : s }
    /// Anything that smells like a credential stays off the screen.
    static func secret(_ s: String) -> Bool {
        matches(s, "(api[_-]?key|secret|passw(or)?d|token|bearer|private[_-]?key|authorization)\\S*\\s*[:=\\s]\\s*['\"]?\\S{6,}|\\b(sk|pk|ghp|gho|xox[bp]|AKIA)[-_A-Za-z0-9]{12,}")
    }

    // MARK: Notes

    /// What the agent said between two steps, ready for a small space: its words, no code or tables.
    static func note(_ raw: String) -> String? {
        // A fence may still be open while the message streams in.
        let prose = raw.replacingOccurrences(of: "```[\\s\\S]*?(```|$)", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "(?m)^[ \\t]*(#+|>|[-*]|\\d+\\.)[ \\t]+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\*\\*|`", with: "", options: .regularExpression)
        var left = 300
        var out: [String] = []
        for l in prose.components(separatedBy: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where l.count > 1 && !l.hasPrefix("|") && !matches(l, "^[-=_*]{3,}$") {
            guard left > 20, out.count < 5 else { break }
            let t = clip(visible(masked(l)), left)
            out.append(t); left -= t.count
        }
        return out.isEmpty ? nil : out.joined(separator: "\n")
    }
    /// Prose talks about tokens and passwords all the time, so only the value itself is covered.
    static func masked(_ s: String) -> String {
        let key = "(?:api[_-]?key|secret|passw(?:or)?d|token|private[_-]?key|authorization)\\w*"
        return ["(?i)(\\bbearer\\s+)(?=\\S*\\d)\\S{6,}",
                "(?i)(\(key)[\"']?\\s*[:=]\\s*)(?!bearer\\b)(?=\\S*[\\d\"'])\\S{6,}",
                "(?i)(\(key)\\s+(?:is|was)\\s+)(?=\\S*\\d)\\S{6,}",
                "()\\b(?:sk|pk|rk|ghp|gho|github_pat|xox[bp]|AKIA|eyJ)[-_.A-Za-z0-9]{12,}",
                "()\\b(?=[A-Za-z_-]*\\d)(?=[\\d_-]*[A-Za-z])[A-Za-z0-9_-]{32,}"]
            .reduce(s) { $0.replacingOccurrences(of: $1, with: "$1•••", options: .regularExpression) }
    }

    // MARK: Wrapping up

    static func headline(_ message: String) -> String {
        let t = plain(message).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.count > 2 } ?? "All done"
        let first = t.range(of: "[.!?](\\s|$)", options: .regularExpression).map { String(t[..<$0.lowerBound]) } ?? t
        let direct = first.replacingOccurrences(of: "^(I've|I have|I)\\s+", with: "", options: .regularExpression)
        return clip(cap(direct), 52)
    }

    /// Suggestions first, then saved replies that don't say the same thing again.
    static func replies(suggested: [String], saved: [String]) -> [String] {
        let dull: Set<String> = ["yes", "now", "the", "to", "it", "a", "this", "please", "go", "ahead", "not", "yet"]
        func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter }.map(String.init)).subtracting(dull) }
        var out = suggested
        for s in saved where !s.isEmpty {
            let w = words(s)
            let same = out.contains { $0.lowercased() == s.lowercased() || (!w.isEmpty && w.isSubset(of: words($0))) }
            if !same { out.append(s) }
        }
        return Array(out.prefix(4))
    }

    /// "Want me to deploy it to the backend?" → ["Yes, go ahead", "Not yet"]; also lifts the offer itself.
    static func suggestions(_ message: String) -> [String] {
        let tail = String(plain(message).suffix(400))
        guard let q = tail.lastIndex(of: "?"), tail.distance(from: q, to: tail.endIndex) < 120 else { return [] }
        let head = tail[..<q]
        let start = head.lastIndex(where: { ".!?\n".contains($0) }).map { head.index(after: $0) } ?? head.startIndex
        let sentence = String(head[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
        let offer = "(?i)^.*?\\b(want me to|would you like me to|should i|shall i|do you want me to|like me to)\\s+"
        guard let r = sentence.range(of: offer, options: .regularExpression) else {
            return matches(sentence, "^(ready|ok|okay|sound|does|is|are|can i|may i|proceed)") ? ["Yes", "Not yet"] : []
        }
        let act = String(sentence[r.upperBound...])
        if matches(act, "\\bor\\b") {
            return act.components(separatedBy: " or ").prefix(2).map { cap(clip($0.trimmingCharacters(in: CharacterSet(charactersIn: " ,")), 30)) }
        }
        return ["Yes, \(clip(act, 28))", "Not yet"]
    }
    /// Replies that set something in motion which is hard to take back.
    static func weighty(_ s: String) -> Bool {
        matches(s, "\\b(deploy|publish|release|ship|launch|go live|push|merge|delete|remove|erase|wipe|drop|reset|overwrite|migrate|rollback|roll back|submit|send|pay|production|prod)")
    }
    static func deploys(_ s: String) -> Bool { matches(s, "\\b(deploy|go live|production|prod)\\b") }

    /// Does this project have anything that could be deployed?
    static func deployable(_ cwd: String) -> Bool {
        guard !cwd.isEmpty, cwd != NSHomeDirectory(), cwd != "/" else { return false }
        let fm = FileManager.default
        let signs = ["vercel.json", ".vercel", "netlify.toml", "fly.toml", "wrangler.toml", "wrangler.jsonc", "firebase.json", "railway.json", "railway.toml", "render.yaml", "Procfile", "app.yaml", "serverless.yml", "supabase", "Dockerfile", "docker-compose.yml", "compose.yaml", "deploy.sh", "scripts/deploy.sh", "main.tf", "k8s"]
        if signs.contains(where: { fm.fileExists(atPath: cwd + "/" + $0) }) { return true }
        if let p = try? String(contentsOfFile: cwd + "/package.json", encoding: .utf8), matches(p, "\"deploy[^\"]*\"\\s*:") { return true }
        if let m = try? String(contentsOfFile: cwd + "/Makefile", encoding: .utf8), matches(m, "(?m)^deploy\\S*:") { return true }
        return ((try? fm.contentsOfDirectory(atPath: cwd + "/.github/workflows")) ?? []).contains { matches($0, "deploy|release") }
    }
    static func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
