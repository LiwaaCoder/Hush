import Foundation

/// Which tool is in the agent's hands, so the notch can show its icon.
/// Decoration only: it's derived from names a server picks for itself, so it's never used on approvals.
enum Tools {
    static let editors = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "com.google.antigravity", "dev.zed.Zed", "com.apple.dt.Xcode", "com.sublimetext.4", "com.jetbrains.intellij", "com.jetbrains.WebStorm", "com.jetbrains.pycharm", "com.google.android.studio"]

    /// The editor this work belongs to: the one the agent lives in, else a fitting one that's open, else its terminal.
    static func editor(host: String?, file: String?, running: Set<String>) -> ToolMark {
        var apps: [String] = []
        if let host, editors.contains(host) { apps.append(host) }
        let ext = ((file ?? "") as NSString).pathExtension.lowercased()
        let fit = ["swift", "m", "xib", "storyboard", "plist"].contains(ext) ? ["com.apple.dt.Xcode"] + editors : editors.filter { $0 != "com.apple.dt.Xcode" }
        apps += fit.filter(running.contains)
        if let host { apps.append(host) }
        return ToolMark(name: "Editor", symbol: "chevron.left.forwardslash.chevron.right", apps: Array(apps.prefix(3)))
    }

    /// Stands for whichever browser this person uses.
    static let browser = "default-browser"
    private static let known: [(String, String, String, [String])] = [
        ("chrome", "Chrome", "globe", ["com.google.Chrome"]),
        ("playwright|puppeteer|browser", "Browser", "safari", ["com.apple.Safari"]),
        ("figma", "Figma", "paintbrush.pointed.fill", ["com.figma.Desktop"]),
        ("slack", "Slack", "bubble.left.and.bubble.right.fill", ["com.tinyspeck.slackmacgap"]),
        ("github|gitlab", "GitHub", "arrow.triangle.branch", ["com.github.GitHubClient"]),
        ("linear", "Linear", "checklist", ["com.linear"]),
        ("jira|atlassian|confluence", "Jira", "checklist", []),
        ("notion", "Notion", "doc.text.fill", ["notion.id"]),
        ("docker|kubernetes|k8s", "Docker", "shippingbox.fill", ["com.docker.docker"]),
        ("postman", "Postman", "paperplane.fill", ["com.postmanlabs.mac"]),
        ("xcode|simulator", "Xcode", "hammer.fill", ["com.apple.dt.Xcode"]),
        ("canva", "Canva", "paintpalette.fill", ["com.canva.CanvaDesktop"]),
        ("telegram", "Telegram", "paperplane.fill", ["ru.keepcoder.Telegram"]),
        ("discord", "Discord", "bubble.left.fill", ["com.hnc.Discord"]),
        ("spotify", "Spotify", "music.note", ["com.spotify.client"]),
        ("gmail|mail|outlook", "Mail", "envelope.fill", ["com.apple.mail"]),
        ("calendar", "Calendar", "calendar", ["com.apple.iCal"]),
        ("drive|dropbox|filesystem", "Files", "folder.fill", []),
        ("supabase|postgres|mysql|sqlite|mongo|redis|database|bigquery", "Database", "cylinder.split.1x2.fill", []),
        ("stripe|paypal", "Payments", "creditcard.fill", []),
        ("sentry|datadog|grafana", "Monitoring", "waveform.path.ecg", []),
        ("vercel|netlify|cloudflare|firebase|railway|fly", "Cloud", "cloud.fill", []),
        ("computer.?use|desktop", "Your Mac", "cursorarrow", []),
        ("memory|context7|docs", "Notes", "book.fill", []),
    ]

    static func mark(tool: String, input: [String: Any]) -> ToolMark? {
        if tool.hasPrefix("mcp__") {
            let parts = tool.components(separatedBy: "__")
            let server = parts.count > 1 ? parts[1] : ""
            if let k = known.first(where: { Phrase.matches(server, $0.0) }) { return ToolMark(name: k.1, symbol: k.2, apps: k.3) }
            let name = Phrase.clip(server.replacingOccurrences(of: "^(plugin|claude_ai)_", with: "", options: .regularExpression).replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression), 18)
            return ToolMark(name: Phrase.cap(name.isEmpty ? "A tool" : name), symbol: "puzzlepiece.extension.fill", apps: [])
        }
        switch tool {
        case "WebSearch", "WebFetch", "web_search": return ToolMark(name: "Web", symbol: "globe", apps: [browser])
        case "Skill": return ToolMark(name: "Skill", symbol: "sparkles", apps: [])
        case "Artifact": return ToolMark(name: "Artifact", symbol: "doc.richtext.fill", apps: [])
        case "Bash", "shell", "exec_command", "unified_exec", "local_shell":
            let c = Phrase.command(input)
            let table = [("^\\s*(docker|kubectl)\\b", "docker"), ("\\b(xcodebuild|xcrun|xcodegen)\\b", "xcode"), ("^\\s*gh\\b|\\bgit\\s+(push|pull|fetch|clone)\\b", "github"),
                         ("\\b(psql|mysql|sqlite3|mongosh|redis-cli|supabase)\\b", "database"), ("\\b(vercel|netlify|wrangler|flyctl|firebase|railway)\\b", "vercel"),
                         ("open\\s+-a\\s+.*chrome", "chrome")]
            guard let hit = table.first(where: { Phrase.matches(c, $0.0) }), let k = known.first(where: { Phrase.matches(hit.1, $0.0) }) else { return nil }
            return ToolMark(name: k.1, symbol: k.2, apps: k.3)
        default: return nil
        }
    }

    /// "mcp__claude-in-chrome__take_screenshot" → "Chrome: take screenshot"
    static func line(_ tool: String, _ m: ToolMark) -> String? {
        guard tool.hasPrefix("mcp__"), let action = tool.components(separatedBy: "__").last, !action.isEmpty else { return nil }
        let words = action.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s*\\bmcp\\b", with: "", options: .regularExpression).lowercased()
        return "\(m.name): \(Phrase.clip(words, 24))"
    }
}
