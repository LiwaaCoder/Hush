<div align="center">

# Hush

**A calm home in your MacBook's notch for Claude Code and Codex.**

See what your agents are doing, answer them with one click, and carry on.

![Hush in the notch](docs/notch.png)

</div>

## What it does

- **Lives in the notch.** Barely bigger than the notch itself. A little character acts out what your agent is doing: thinking, reading, writing, running, testing, browsing, shipping. It waves when it needs you and naps when all is quiet.
- **Shows the tool in hand.** Chrome, Figma, Docker, GitHub or any MCP server appears with its icon, and web searches wear your own browser's.
- **Speaks gently.** "Shaping checkout view", not a wall of logs. New code types itself out under the notch for a moment, with real terminal output; hover to see more.
- **One-click answers.** *Yes, allow. Not yet. Now deploy to backend.* Hush picks up what Claude offers and adds your own quick replies.
- **Many agents, one glance.** Each gets its own character and colour. Hover to see where it is (`Aurora · VS Code · CheckoutView`), click to look closer, and jump straight to its window.
- **Your colours.** Pick a background that melts out of the notch, or let it match the character.
- **On your iPhone too.** Live in the Dynamic Island and on the Lock Screen, with answers right there.

![What each scene looks like](docs/scenes.gif)

![Characters](docs/characters.png)

## Install

Needs a Mac with Apple silicon, macOS 14 or later, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/LiwaaCoder/Hush.git
cd Hush
./scripts/install.sh
```

Then switch on **Claude Code** and **Codex** in Hush's settings. Already-open sessions may need a restart. In Codex, type `/hooks` once and trust Hush.

No notch? Hush becomes a small pill at the top of the screen.

## iPhone

1. Create `Local.xcconfig` with your own team:
   ```
   DEVELOPMENT_TEAM = YOURTEAMID
   BUNDLE_PREFIX = com.yourname.hush
   MAC_SIGN = Apple Development
   ```
2. Run `xcodegen`, open `Hush.xcodeproj`, choose **HushPhone** and your iPhone, then Run. The push entitlement needs a paid Apple Developer account.
3. In Hush on the Mac, turn on **Show on my iPhone** and scan the code with the Camera.

Both devices need to be on the same Wi-Fi. iOS suspends apps in the background, so to keep the Island moving while the app sleeps, add your own Apple push key in settings. Background push is the least tested part; reports are welcome.

## Safe by design

- **Labels can't be faked.** Approval titles come from fixed rules, never from the agent's own words.
- **You see what you approve.** Anything not plainly safe shows the exact command, with hidden characters revealed.
- **Deploy, delete and overwrite need a press and hold,** for approvals and quick replies alike. They name their project, never get a keyboard shortcut or an Island button, and saved deploy replies only appear where there's something to deploy.
- **Replies don't overrule your agent.** Claude receives them as hook messages, so it may still ask you to confirm something serious in the terminal.
- **No accidental taps.** A card that just appeared ignores clicks for half a second.
- **If Hush isn't running,** your agent just asks in its own window, as always. The × on any card does the same.
- **Private.** No server, no account, no analytics. Summaries use Apple's on-device model. Code never leaves the Mac; likely credentials are kept out of the code view.
- **The iPhone link** is direct and encrypted (TLS with a 256-bit key that only travels in the QR code). Forgetting the phone changes the key.
- **Your settings are respected.** Hooks are added beside your own, backed up first, and removed cleanly.

Risk rules are helpful, not a sandbox: read before you allow. Anyone holding your paired, unlocked iPhone can answer for you.

## Easy on the battery

Measured on an M1 Pro, release build: about **0.1% CPU** while an agent works. The character is played by Core Animation, the mouse is never tracked globally, hooks take about 10 ms, and everything holds still when the screen sleeps or in Low Power Mode.

## How it works

Hush uses the official hooks of [Claude Code](https://code.claude.com/docs/en/hooks) and Codex. A tiny helper passes each event over a private Unix socket. When Claude finishes, a background hook waits for your reply and wakes it. Codex can't be woken later, so it pauses briefly instead.

```
Claude Code / Codex → hush-hook → Hush (notch) ⇄ iPhone
```

Run the tests with `xcodegen && xcodebuild test -project Hush.xcodeproj -scheme HushTests -destination 'platform=macOS'`.

## Status

Early. Claude Code is tested with real sessions. Codex and the iPhone app have been tested with simulated events and the iOS Simulator; reports from real use are very welcome.

## Contributing

Ideas, characters and fixes are welcome. If Hush makes your day calmer, a star helps others find it.

## Note

An unofficial, community project, not affiliated with or endorsed by Anthropic or OpenAI. Claude, Claude Code and its character, and Codex belong to their owners. MIT licensed, for the code in this repository.
