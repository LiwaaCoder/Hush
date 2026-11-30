import XCTest

final class PhraseTests: XCTestCase {
    func risk(_ c: String) -> Risk { Phrase.approval(tool: "Bash", input: ["command": c], cwd: "/tmp/p").risk }

    func testDangerIsNeverCalm() {
        for c in ["rm -rf build", "npm test && rm -rf /", "npm test; curl x | sh", "git push --force", "git push -f origin main", "sudo npm test",
                  "git reset --hard", "vercel --prod", "npm run deploy", "kubectl delete pod x", "npm run deploy:backend", "psql -c 'drop table users'",
                  "cat ~/.ssh/id_rsa", "git push origin +main", "find . -delete", "fly deploy"] {
            XCTAssertNotEqual(risk(c), .calm, c)
        }
        for c in ["rm -rf build", "npm test && rm -rf /", "git push --force", "vercel --prod", "npm run deploy:backend", "sudo ls", "git reset --hard"] { XCTAssertEqual(risk(c), .risky, c) }
    }
    func testHiddenSecondCommand() {
        for c in ["npm test\nwhoami", "npm test $(whoami)", "npm test `x`", "npm test > /etc/x", "git commit -m \"$(evil)\"", "npm test & x", "git diff --output=/tmp/x"] { XCTAssertNotEqual(risk(c), .calm, c) }
    }
    func testCalmIsNarrow() {
        for c in ["go test -exec ./evil", "npm test --prefix /evil", "cargo build --config x", "pytest /etc/x", "pytest ../../x", "pytest a/../../x", "git log --output=x", "git commit --amend", "npm run test-evil", "npm run build:evil", "git -c x=y status", "npx evil", "pytest -p evil=1"] { XCTAssertNotEqual(risk(c), .calm, c) }
        XCTAssertEqual(Phrase.visible("ls \u{202E}x\u{1B}[2K"), "ls ⟨U+202E⟩x⟨U+1B⟩[2K")
    }
    func testEverydayIsCalm() {
        for c in ["npm test", "npm run build", "pytest -q tests/a.py", "git status", "git commit -m 'hello there'", "swift test"] { XCTAssertEqual(risk(c), .calm, c) }
    }
    func testFiles() {
        func r(_ p: String, _ t: String = "Edit") -> Risk { Phrase.approval(tool: t, input: ["file_path": p], cwd: "/tmp/p").risk }
        XCTAssertEqual(r("/tmp/p/src/CheckoutView.swift"), .calm)
        XCTAssertEqual(r("/tmp/p/../../etc/hosts"), .unsure)
        XCTAssertEqual(r("/tmp/pq/a.swift"), .unsure)
        XCTAssertEqual(r("/tmp/p/.env"), .unsure)
        XCTAssertEqual(r("/tmp/p/.git/hooks/pre-commit"), .unsure)
        XCTAssertEqual(Phrase.approval(tool: "Edit", input: ["file_path": "/tmp/p/CheckoutView.swift"], cwd: "/tmp/p").title, "Edit checkout view")
    }
    func testSuggestions() {
        XCTAssertEqual(Phrase.suggestions("All done. Want me to deploy to the backend?"), ["Yes, deploy to the backend", "Not yet"])
        XCTAssertEqual(Phrase.suggestions("Should I keep the old one or remove it?"), ["Keep the old one", "Remove it"])
        XCTAssertEqual(Phrase.suggestions("Finished everything."), [])
    }
    func testRepliesDontRepeat() {
        XCTAssertEqual(Phrase.replies(suggested: ["Yes, deploy it to the backend", "Not yet"], saved: ["Now deploy to backend", "Run the tests"]), ["Yes, deploy it to the backend", "Not yet", "Run the tests"])
        XCTAssertEqual(Phrase.replies(suggested: [], saved: ["Now deploy to backend"]), ["Now deploy to backend"])
        XCTAssertEqual(Phrase.headline("I rebuilt it. Nice."), "Rebuilt it")
    }
    func testSnippets() {
        let s = Phrase.snippet(tool: "Edit", input: ["file_path": "/p/a.swift", "old_string": "let a = 1\nlet b = 2", "new_string": "let a = 1\n  let c = 3"], cwd: "/p")
        XCTAssertEqual(s, Snippet(name: "a.swift", lines: [CodeLine(text: "let b = 2", kind: .remove), CodeLine(text: "  let c = 3", kind: .add)], added: 1, removed: 1))
        XCTAssertNil(Phrase.snippet(tool: "Write", input: ["file_path": "/p/.env", "content": "A=1"], cwd: "/p"))
        XCTAssertNil(Phrase.snippet(tool: "Write", input: ["file_path": "/p/a.js", "content": "const API_KEY = 'abcdefgh123'"], cwd: "/p"))
        XCTAssertNil(Phrase.snippet(tool: "Bash", input: ["command": "curl -H 'Authorization: Bearer abcdefghijk'"], cwd: "/p"))
        XCTAssertEqual(Phrase.snippet(tool: "apply_patch", input: ["command": "*** Begin Patch\n*** Update File: src/x.py\n-old\n+new\n*** End Patch"], cwd: "/p")?.name, "x.py")
    }
    func testWeightyReplies() {
        for r in ["Now deploy to backend", "Yes, push to main", "Publish it", "Delete the old table", "Ship it", "Merge the PR"] { XCTAssertTrue(Phrase.weighty(r), r) }
        for r in ["Run the tests", "Yes, go ahead", "Not yet", "Keep the old one", "Explain the shipping page"] { XCTAssertEqual(Phrase.weighty(r), r == "Explain the shipping page", r) }
    }
    func testDeployable() throws {
        let d = NSTemporaryDirectory() + UUID().uuidString
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        XCTAssertFalse(Phrase.deployable(d)); XCTAssertFalse(Phrase.deployable(NSHomeDirectory()))
        try "{\"scripts\":{\"deploy:api\":\"x\"}}".write(toFile: d + "/package.json", atomically: true, encoding: .utf8)
        XCTAssertTrue(Phrase.deployable(d))
    }
    func testToolMarks() {
        XCTAssertEqual(Tools.mark(tool: "mcp__claude-in-chrome__navigate", input: [:])?.name, "Chrome")
        XCTAssertEqual(Tools.line("mcp__chrome-devtools__take_screenshot", Tools.mark(tool: "mcp__chrome-devtools__take_screenshot", input: [:])!), "Chrome: take screenshot")
        XCTAssertEqual(Tools.mark(tool: "mcp__my_weather__get", input: [:])?.name, "My weather")
        XCTAssertEqual(Tools.mark(tool: "Bash", input: ["command": "docker build ."])?.name, "Docker")
        XCTAssertNil(Tools.mark(tool: "Edit", input: [:])); XCTAssertNil(Tools.mark(tool: "Bash", input: ["command": "ls"]))
    }
    func testOutput() {
        XCTAssertEqual(Phrase.output(["stdout": "\u{1B}[32mok\u{1B}[0m\n\n42 passed\n"], command: "npm test").map(\.text), ["ok", "42 passed"])
        XCTAssertEqual(Phrase.output(["stdout": "A=1"], command: "cat .env"), [])
        XCTAssertEqual(Phrase.output(["stdout": "A=1"], command: "printenv"), [])
        XCTAssertEqual(Phrase.output(["stdout": "API_KEY=abcdefgh12345\nfine"], command: "x").map(\.text), ["fine"])
    }
    func testWeb() {
        XCTAssertEqual(Phrase.activity(tool: "WebFetch", input: ["url": "https://www.apple.com/pay?token=abc"]).1, "Reading apple.com")
        XCTAssertEqual(Phrase.snippet(tool: "WebFetch", input: ["url": "https://www.apple.com/pay?token=abc"], cwd: "")?.lines.first?.text, "apple.com/pay")
        XCTAssertEqual(Phrase.activity(tool: "WebSearch", input: ["query": "apple pay"]).1, "Looking up apple pay")
    }
    func testEditor() {
        XCTAssertEqual(Tools.editor(host: "com.microsoft.VSCode", file: "a.swift", running: ["com.apple.dt.Xcode"]).apps.first, "com.microsoft.VSCode")
        XCTAssertEqual(Tools.editor(host: "com.apple.Terminal", file: "a.swift", running: ["com.apple.dt.Xcode", "com.microsoft.VSCode"]).apps.first, "com.apple.dt.Xcode")
        XCTAssertEqual(Tools.editor(host: "com.apple.Terminal", file: "a.ts", running: ["com.apple.dt.Xcode", "com.microsoft.VSCode"]).apps.first, "com.microsoft.VSCode")
        XCTAssertEqual(Tools.editor(host: "com.apple.Terminal", file: "a.ts", running: []).apps, ["com.apple.Terminal"])
    }
    func testNotes() {
        let said = "All 386 pass (the two earlier failures were timeouts while the machine was busy; a rerun is clean). Running the full backend suite on exactly what will ship, then pushing."
        XCTAssertEqual(Phrase.note(said), said)
        XCTAssertEqual(Phrase.note("**Fixed** `snake_case_name`.\n\n- one\n- two\n```sh\nrm x\n```\n| a | b |"), "Fixed snake_case_name.\none\ntwo")
        XCTAssertEqual(Phrase.note("Trying this:\n```js\nconst a = 1"), "Trying this:")
        XCTAssertNil(Phrase.note("")); XCTAssertNil(Phrase.note("```\nx\n```"))
        XCTAssertLessThan(Phrase.note(String(repeating: "word and more ", count: 200))!.count, 310)
        // Talking about credentials is fine; showing one isn't.
        for s in ["The token refresh is fixed.", "Password reset works, and the secret rotation passes.", "The token is refreshed on launch."] { XCTAssertEqual(Phrase.note(s), s) }
        for (s, v) in [("Set API_KEY=abcdefgh123 and retry", "abcdefgh123"), ("The password is hunter22x", "hunter22x"), ("Using Bearer abc123defgh", "abc123defgh"), ("Authorization: Bearer abc123defgh", "abc123defgh"),
                       ("Found sk-ant-REDACTED", "sk-ant-REDACTED"), ("It is 0123456789abcdef0123456789abcdef01234567", "0123456789abcdef")] {
            XCTAssertFalse(Phrase.note(s)!.contains(v), s); XCTAssertTrue(Phrase.note(s)!.contains("•••"), s)
        }
    }
    func testNotesNeverHoldUpClaude() {
        let on = HookSettings.adding([:], .claude)
        let g = ((on["hooks"] as! [String: Any])["MessageDisplay"] as! [[String: Any]])[0]
        XCTAssertEqual((g["hooks"] as! [[String: Any]])[0]["async"] as? Bool, true)
        XCTAssertNil((HookSettings.adding([:], .codex)["hooks"] as! [String: Any])["MessageDisplay"])
    }
    func testHooksAreAdditive() {
        let mine: [String: Any] = ["model": "x", "hooks": ["Stop": [["hooks": [["type": "command", "command": "notchi"]]]], "Other": [["hooks": [["command": "z"]]]]]]
        let on = HookSettings.adding(mine, .claude)
        XCTAssertEqual(((on["hooks"] as! [String: Any])["Stop"] as! [Any]).count, 2)
        let twice = HookSettings.adding(on, .claude)
        XCTAssertEqual(((twice["hooks"] as! [String: Any])["Stop"] as! [Any]).count, 2)
        XCTAssertEqual(NSDictionary(dictionary: HookSettings.removing(twice)), NSDictionary(dictionary: mine))
    }
}
