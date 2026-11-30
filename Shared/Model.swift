import Foundation

enum AgentKind: String, Codable, Hashable {
    case claude, codex
    var name: String { self == .claude ? "Claude" : "Codex" }
}
enum Phase: String, Codable, Hashable { case working, asking, done }
enum Bead: String, Codable, Hashable { case look, shape, run, web, help, ship }
enum Risk: String, Codable, Hashable { case calm, unsure, risky }
enum AskKind: String, Codable, Hashable { case permission, question, plan, reply }

struct Choice: Codable, Hashable, Identifiable {
    enum Weight: String, Codable { case primary, plain, quiet }
    var id: String
    var label: String
    var weight: Weight = .plain
    /// Hard to undo: needs a press and hold, and never appears as an Island button.
    var hold: Bool? = nil
}

struct Ask: Codable, Hashable, Identifiable {
    var id: String
    var kind: AskKind
    var title: String
    var detail: String?
    var risk: Risk = .calm
    var choices: [Choice]
    var multi = false
}

enum Character_: String, Codable, Hashable, CaseIterable, Identifiable {
    case critter, cat, ghost, robot, frog, duck, prompt
    var id: String { rawValue }
}
struct Avatar: Codable, Hashable {
    var character: Character_
    var hue: Int
    static let hues = 6
}

/// A glimpse of what's being written. Mac only: it never travels to the phone.
struct Snippet: Codable, Hashable {
    var name: String
    var lines: [String]
    var added: Int
    var removed: Int
}

struct SessionState: Codable, Hashable, Identifiable {
    var id: String
    var agent: AgentKind
    var project: String
    var title: String       // what it's about, a few words
    var line: String        // what is happening right now, a few words
    var phase: Phase
    var beads: [Bead]
    var files: Int
    var started: Double     // unix time
    var ask: Ask?
    var snippet: Snippet?
    var avatar: Avatar?
    /// Where it lives: the app, and the page it's on.
    var app: String?
    var page: String?
    var place: String { [project, app, page].compactMap { $0 }.joined(separator: " · ") }
}

struct Snapshot: Codable, Hashable {
    var mac: String
    var sessions: [SessionState]
}

/// Everything that travels between Mac and iPhone.
struct Wire: Codable {
    struct Answer: Codable { var ask: String; var choices: [String]; var text: String? }
    var snapshot: Snapshot?
    var answer: Answer?
    var acceptedAsk: String?
    var rejectedAsk: String?
    var activityToken: String?
    var startToken: String?
}

extension Array where Element == SessionState {
    /// The one session worth showing first.
    var focus: SessionState? {
        let rank: (SessionState) -> Int = { s in
            if let k = s.ask?.kind, k != .reply { return 0 }
            return s.phase == .working ? 1 : 2
        }
        return self.min { (rank($0), -$0.started) < (rank($1), -$1.started) }
    }
}
