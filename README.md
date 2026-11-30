<div align="center">

# Hush

**A calm home in your MacBook's notch for Claude Code and Codex.**

See what your agents are doing, answer them with one click, and carry on.

![Hush in the notch](docs/notch.png)

</div>

## What it does

**Small until you need it.** Hush is barely bigger than the notch. Hover and it opens; look away and it tucks back in. Only a real question opens it by itself.

**A character that acts it out.** Thinking, reading, writing, running, testing, browsing, calling helpers, shipping. It waves when it needs you and naps when all is quiet.

![Scenes](docs/scenes.gif)

**What it says, as it says it.** "All 386 pass. Running the full suite, then pushing." Lines like that, spoken between two steps, show under the notch long enough to read, and stay in the card. (Claude Code only, for now.)

**Real code, live.** New lines type themselves out under the notch with `+` and `−`, next to the command that ran and what it really printed. Searches appear in a little search bar.

![Live code, terminal and search](docs/live.png)

**The tool in hand.** Your editor while it codes, your browser while it searches, and Chrome, Docker, Figma, GitHub, a database or any MCP server when it uses one, as flat little tiles.

**One-click answers.** *Yes, allow. Not yet. Run the tests.* Hush picks up what your agent offers and adds your own quick replies, or you type your own. Anything serious takes a press and hold.

**Many agents, one glance.** Each gets its own character and colour. Hover to see where it is (`Aurora · VS Code · CheckoutView`), click to look closer, and jump straight to its window.

![Characters](docs/characters.png)

**Yours.** Choose the character, the background, the sounds, and how much code you want to see.

**On your iPhone too.** Live in the Dynamic Island and on the Lock Screen, with answers right there.

## Install

Needs a Mac with Apple silicon, macOS 14 or later, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/LiwaaCoder/Hush.git
cd Hush
./scripts/install.sh
```

Then switch on **Claude Code** and **Codex** in Hush's settings. Already-open sessions may need a restart. After updating Hush, open settings and press **Update** if it's shown. In Codex, type `/hooks` once and trust Hush.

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
- **Private.** No server, no account, no analytics. Summaries use Apple's on-device model. Code and what the agent says mid-task never leave the Mac. Likely credentials, `.env` files and web address details are kept out of the code view, and likely passwords and keys are covered in what it says, though no filter catches everything: turn **Show code** and **Show what it says while working** off when sharing your screen.
- **The iPhone link** is direct and encrypted (TLS with a 256-bit key that only travels in the QR code). Forgetting the phone changes the key.
- **Your settings are respected.** Hooks are added beside your own, backed up first, and removed cleanly.

Risk rules are helpful, not a sandbox: read before you allow. Anyone holding your paired, unlocked iPhone can answer for you.

## Easy on the battery

Characters, scenes and icons are played by Core Animation, so Hush itself stays near **0% CPU** while an agent works. Code typing uses a few percent for a couple of seconds at a time. The mouse is never tracked globally, hooks take about 10 ms, and everything holds still when the screen sleeps or in Low Power Mode. Measured on an M1 Pro.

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
