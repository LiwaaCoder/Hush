import ActivityKit
import AppIntents

/// The button inside the Dynamic Island. Runs in the app, and asks for Face ID if the phone is locked.
struct AnswerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Answer"
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "Ask") var ask: String
    @Parameter(title: "Choice") var choice: String
    init() {}
    init(ask: String, choice: String) { self.ask = ask; self.choice = choice }
    func perform() async throws -> some IntentResult {
        #if !HUSH_LIVE
        await MacLink.shared.answerFromIsland(ask: ask, choice: choice)
        #endif
        return .result()
    }
}
