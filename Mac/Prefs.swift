import Foundation
import SwiftUI

@MainActor final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard
    @Published var replies: [String] { didSet { d.set(replies, forKey: "replies") } }
    @Published var backdrop: Backdrop { didSet { d.set(backdrop.rawValue, forKey: "backdrop") } }
    @Published var home: Character_ { didSet { d.set(home.rawValue, forKey: "home") } }
    @Published var stay: Bool { didSet { d.set(stay, forKey: "stay") } }
    @Published var code: Bool { didSet { d.set(code, forKey: "code") } }
    @Published var peek: Bool { didSet { d.set(peek, forKey: "peek") } }
    @Published var notes: Bool { didSet { d.set(notes, forKey: "notes") } }
    @Published var pop: Bool { didSet { d.set(pop, forKey: "pop") } }
    @Published var sound: Bool { didSet { d.set(sound, forKey: "sound") } }
    @Published var shortcuts: Bool { didSet { d.set(shortcuts, forKey: "shortcuts") } }
    @Published var codexHold: Bool { didSet { d.set(codexHold, forKey: "codexHold") } }
    @Published var phoneOn: Bool { didSet { d.set(phoneOn, forKey: "phoneOn") } }
    @Published var apnsKeyPath: String { didSet { d.set(apnsKeyPath, forKey: "apnsKeyPath") } }
    @Published var apnsKeyID: String { didSet { d.set(apnsKeyID, forKey: "apnsKeyID") } }
    @Published var apnsTeam: String { didSet { d.set(apnsTeam, forKey: "apnsTeam") } }
    private init() {
        replies = d.stringArray(forKey: "replies") ?? ["Now deploy to backend", "Run the tests"]
        backdrop = Backdrop(rawValue: d.string(forKey: "backdrop") ?? "") ?? .midnight
        home = Avatar.home
        stay = d.object(forKey: "stay") as? Bool ?? false
        code = d.object(forKey: "code") as? Bool ?? true
        peek = d.object(forKey: "peek") as? Bool ?? true
        notes = d.object(forKey: "notes") as? Bool ?? true
        pop = d.object(forKey: "pop") as? Bool ?? true
        sound = d.object(forKey: "sound") as? Bool ?? true
        shortcuts = d.object(forKey: "shortcuts") as? Bool ?? true
        codexHold = d.object(forKey: "codexHold") as? Bool ?? true
        phoneOn = d.bool(forKey: "phoneOn")
        apnsKeyPath = d.string(forKey: "apnsKeyPath") ?? ""
        apnsKeyID = d.string(forKey: "apnsKeyID") ?? ""
        apnsTeam = d.string(forKey: "apnsTeam") ?? ""
    }
    static let folder: URL = {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Hush")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: u.path)
        return u
    }()
}
