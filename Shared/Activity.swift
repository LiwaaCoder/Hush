#if os(iOS)
import ActivityKit

struct HushAttributes: ActivityAttributes {
    /// Deliberately never carries raw commands or code: this can pass through Apple's push service.
    struct ContentState: Codable, Hashable {
        var agent: AgentKind
        var avatar: Avatar?
        var phase: Phase
        var title: String
        var line: String
        var beads: [Bead]
        var started: Double
        var askID: String?
        var askTitle: String?
        var buttons: [Choice]
        var more: Bool
    }
    var mac: String
}
#endif

/// Shared so the Mac can push exactly what the phone would have shown.
struct LiveState: Codable, Hashable {
    var agent: AgentKind
    var avatar: Avatar?
    var phase: Phase
    var title: String
    var line: String
    var beads: [Bead]
    var started: Double
    var askID: String?
    var askTitle: String?
    var buttons: [Choice]
    var more: Bool

    init(_ s: SessionState) {
        agent = s.agent; avatar = s.avatar; phase = s.phase; title = s.title; line = s.line
        beads = Array(s.beads.suffix(8)); started = s.started
        askID = s.ask?.id; askTitle = s.ask?.title
        // Anything not plainly safe is opened in the app, where the details are visible.
        let easy = s.ask.map { $0.risk == .calm && !$0.multi && !($0.kind == .question && $0.choices.count > 3) } ?? false
        buttons = easy ? Array((s.ask?.choices ?? []).filter { $0.id != "always" && $0.hold != true }.prefix(3)) : []
        more = s.ask.map { !easy || $0.choices.contains { $0.hold == true } } ?? false
    }
}
