import AppKit
import SwiftUI

/// The tool's own icon if it's installed here, otherwise a simple symbol. Bobs gently via Core Animation.
struct ToolIcon: View {
    var mark: ToolMark
    var size: CGFloat
    var moving = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hushResting) private var resting
    var body: some View {
        IconSprite(mark: mark, size: size, moving: moving && !reduceMotion && !resting)
            .frame(width: size, height: size).help(mark.name).accessibilityLabel(mark.name)
    }
}

struct IconSprite: NSViewRepresentable {
    var mark: ToolMark
    var size: CGFloat
    var moving: Bool
    @MainActor private static var cache: [String: CGImage] = [:]

    @MainActor private func image() -> CGImage? {
        let key = "\(mark.apps)\(mark.symbol)\(size)"
        if let c = Self.cache[key] { return c }
        var rect = CGRect(x: 0, y: 0, width: size * 2, height: size * 2)
        var found: NSImage?
        if let app = mark.apps.lazy.compactMap({
            $0 == Tools.browser ? NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }).first {
            found = NSWorkspace.shared.icon(forFile: app.path)
        } else if let s = NSImage(systemSymbolName: mark.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size * 1.5, weight: .semibold).applying(.init(paletteColors: [.white]))) {
            // keep the symbol's own proportions inside the square
            let canvas = NSImage(size: NSSize(width: size * 2, height: size * 2))
            canvas.lockFocus()
            let k = min(size * 2 / s.size.width, size * 2 / s.size.height, 1)
            let w = s.size.width * k, h = s.size.height * k
            s.draw(in: NSRect(x: size - w / 2, y: size - h / 2, width: w, height: h))
            canvas.unlockFocus()
            found = canvas
        }
        guard let cg = found?.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        if Self.cache.count > 40 { Self.cache.removeAll() }
        Self.cache[key] = cg
        return cg
    }
    func makeNSView(context: Context) -> SpriteView { SpriteView() }
    func updateNSView(_ v: SpriteView, context: Context) {
        guard let i = image() else { return }
        v.bob("\(mark.apps)\(mark.symbol)\(size)\(moving)", image: i, size: size, moving: moving)
    }
}
