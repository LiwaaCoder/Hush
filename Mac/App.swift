import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@main enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let d = AppDelegate()
        app.delegate = d
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { app.run() }
    }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ f: NSRect, to s: NSScreen?) -> NSRect { f }
}

final class IslandHost: NSHostingView<IslandView> {
    var onHover: (Bool) -> Void = { _ in }
    /// One click is enough, even when another app is in front.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isOpaque: Bool { false }
    private var area: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a); area = a
    }
    override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); if e.trackingArea === area { onHover(true) } }
    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); if e.trackingArea === area { onHover(false) } }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = Store()
    let model = IslandModel()
    var phone: PhoneLink!
    private var server: HookServer!
    private var panel: IslandPanel!
    private var settings: NSWindow?
    private var bag: Set<AnyCancellable> = []
    private var keys: [EventHotKeyRef] = []
    private var status: NSStatusItem!
    private var leave: DispatchWorkItem?

    func applicationDidFinishLaunching(_ n: Notification) {
        server = HookServer { [weak self] c in MainActor.assumeIsolated { self?.store.handle(c) } }
        let sock = Prefs.folder.appendingPathComponent("hush.sock").path
        guard server.start(path: sock) else { NSApp.terminate(nil); return }
        installHelper()
        phone = PhoneLink(store: store)
        buildPanel()
        buildMenu()
        watchPower()
        installKeyHandler()
        store.$sessions.receive(on: RunLoop.main).sink { [weak self] s in self?.syncKeys(s); if s.isEmpty { self?.hover(false) } }.store(in: &bag)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        if CommandLine.arguments.contains("--settings") { openSettings() }
        #if DEBUG
        watchRender()
        #endif
    }

    #if DEBUG
    /// HUSH_RENDER=/path.png + SIGUSR1 draws the island (or settings) to a file, for checking the look.
    private var renderSignal: DispatchSourceSignal?
    private func watchRender() {
        guard let path = ProcessInfo.processInfo.environment["HUSH_RENDER"] else { return }
        signal(SIGUSR1, SIG_IGN)
        let s = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        s.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let v = self?.settings?.contentView ?? self?.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                let img = NSImage(size: v.bounds.size)
                img.lockFocus()
                NSColor(calibratedRed: 0.62, green: 0.68, blue: 0.76, alpha: 1).setFill(); v.bounds.fill()
                rep.draw(in: v.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                img.unlockFocus()
                if let t = img.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
            }
        }
        s.resume(); renderSignal = s
    }
    #endif

    private func installHelper() {
        guard let src = Bundle.main.url(forAuxiliaryExecutable: "hush-hook") else { return }
        let bin = Prefs.folder.appendingPathComponent("bin")
        try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let dst = bin.appendingPathComponent("hush-hook"), tmp = bin.appendingPathComponent(".new")
        try? FileManager.default.removeItem(at: tmp)
        if (try? FileManager.default.copyItem(at: src, to: tmp)) != nil { rename(tmp.path, dst.path) }
    }

    // MARK: Panel

    private func buildPanel() {
        panel = IslandPanel(contentRect: .init(x: 0, y: 0, width: 270, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .init(Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let host = IslandHost(rootView: IslandView(store: store, model: model, openSettings: { [weak self] in self?.openSettings() }))
        host.onHover = { [weak self] in self?.hover($0) }
        model.$size.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] in self?.fit($0) }.store(in: &bag)
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        place()
        panel.orderFrontRegardless()
    }

    private var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }
    private func place() {
        guard let s = screen else { return }
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, s.safeAreaInsets.top > 0 {
            model.notch = .init(width: r.minX - l.maxX, height: s.safeAreaInsets.top)
        } else {
            model.notch = .init(width: 90, height: 28)
        }
        let f = panel.frame.size
        panel.setFrameOrigin(.init(x: (s.frame.midX - f.width / 2).rounded(), y: s.frame.maxY - f.height))
    }

    // MARK: The window is exactly as big as the island, so it only ever catches clicks meant for it,
    // whichever app is in front, and nothing has to follow the mouse.

    private var shrink: DispatchWorkItem?
    private func fit(_ size: CGSize) {
        guard let s = screen, size.width > 1, size.height > 1 else { return }
        func set(_ w: CGFloat, _ h: CGFloat) {
            let f = NSRect(x: (s.frame.midX - w / 2).rounded(), y: s.frame.maxY - h, width: w, height: h)
            if panel.frame != f { panel.setFrame(f, display: true) }
        }
        let now = panel.frame.size
        set(max(now.width, size.width), max(now.height, size.height))
        shrink?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            set(size.width, size.height)
            self.panel.hasShadow = size.height > 60
            self.panel.invalidateShadow()
            self.hover(NSMouseInRect(NSEvent.mouseLocation, self.panel.frame.insetBy(dx: 0, dy: -1), false))
        }
        shrink = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: w)
    }
    private func hover(_ inside: Bool) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HUSH_HOVER"] != nil { if !model.hovering { model.hovering = true }; return }
        #endif
        if inside, !store.sessions.isEmpty {
            leave?.cancel(); leave = nil
            if !model.hovering { model.hovering = true }
        } else if model.hovering, leave == nil, !model.typing {
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.leave = nil
                // The card may have grown or shrunk under a resting pointer.
                if NSMouseInRect(NSEvent.mouseLocation, self.panel.frame.insetBy(dx: 0, dy: -1), false), !self.store.sessions.isEmpty { return }
                self.model.hovering = false; self.model.selected = nil; self.model.choosing = nil
            }
            leave = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
        }
    }
    private func watchPower() {
        let ws = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false), (NSWorkspace.sessionDidResignActiveNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.resting = asleep || ProcessInfo.processInfo.isLowPowerModeEnabled }
            }
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.resting = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
        model.resting = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    // MARK: Shortcuts, only alive while something calm is being asked

    private func installKeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, e, ctx in
            var id = EventHotKeyID()
            GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let me = Unmanaged<AppDelegate>.fromOpaque(ctx!).takeUnretainedValue()
            MainActor.assumeIsolated { me.hotKey(id.id) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
    private func keyAsk(_ s: [SessionState]) -> Ask? {
        guard let a = store.focus?.ask, a.kind == .permission, a.risk == .calm else { return nil }
        return a
    }
    private func syncKeys(_ s: [SessionState]) {
        let want = keyAsk(s) != nil && Prefs.shared.shortcuts
        if want, keys.isEmpty {
            for (i, code) in [kVK_ANSI_Y, kVK_ANSI_N].enumerated() {
                var ref: EventHotKeyRef?
                RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x48555348, id: UInt32(i)), GetApplicationEventTarget(), 0, &ref)
                if let ref { keys.append(ref) }
            }
        } else if !want { keys.forEach { UnregisterEventHotKey($0) }; keys = [] }
    }
    private func hotKey(_ id: UInt32) {
        guard let a = keyAsk(store.sessions) else { return }
        store.answer(a.id, choices: [id == 0 ? "allow" : "deny"])
    }

    // MARK: Menu & settings

    private func buildMenu() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "circle.dotted.circle", accessibilityDescription: "Hush")
        let m = NSMenu()
        m.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Hush", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = m
        // so ⌘C/⌘V work in text fields
        let main = NSMenu(), edit = NSMenuItem(), sub = NSMenu(title: "Edit")
        sub.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        sub.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        sub.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        sub.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(NSMenuItem()); edit.submenu = sub; main.addItem(edit)
        NSApp.mainMenu = main
    }
    @objc func openSettings() {
        if settings == nil {
            let w = NSWindow(contentRect: .init(x: 0, y: 0, width: 460, height: 600), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Hush"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(phone: phone))
            w.center()
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }
}
