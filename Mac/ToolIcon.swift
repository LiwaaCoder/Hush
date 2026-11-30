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
        let px = size * 3
        var found: NSImage?
        if let app = mark.apps.lazy.compactMap({
            $0 == Tools.browser ? NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }).first { found = NSWorkspace.shared.icon(forFile: app.path) }
        guard let c = CGContext(data: nil, width: Int(px), height: Int(px), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // One flat tile for everything: the icon's own art without its margin or shadow, or a plain symbol on colour.
        let tile = CGRect(x: 0, y: 0, width: px, height: px)
        c.addPath(CGPath(roundedRect: tile, cornerWidth: px * 0.25, cornerHeight: px * 0.25, transform: nil)); c.clip()
        let ns = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
        ns.imageInterpolation = .high
        if let found {
            let grow = px * 0.125
            found.draw(in: tile.insetBy(dx: -grow, dy: -grow), from: .zero, operation: .sourceOver, fraction: 1)
        } else {
            Self.tint(mark.symbol).setFill(); tile.fill()
            if let s = NSImage(systemSymbolName: mark.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: px * 0.5, weight: .bold).applying(.init(paletteColors: [.white]))) {
                let k = min(px * 0.66 / s.size.width, px * 0.66 / s.size.height, 1), w = s.size.width * k, h = s.size.height * k
                s.draw(in: NSRect(x: (px - w) / 2, y: (px - h) / 2, width: w, height: h))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = c.makeImage() else { return nil }
        if Self.cache.count > 40 { Self.cache.removeAll() }
        Self.cache[key] = cg
        return cg
    }
    /// A steady flat colour per symbol.
    private static func tint(_ symbol: String) -> NSColor {
        let flats: [(CGFloat, CGFloat, CGFloat)] = [(0.22, 0.52, 0.96), (0.55, 0.40, 0.92), (0.16, 0.65, 0.53), (0.93, 0.45, 0.36), (0.90, 0.60, 0.18), (0.86, 0.36, 0.60)]
        let c = flats[symbol.unicodeScalars.reduce(0) { $0 + Int($1.value) } % flats.count]
        return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }
    func makeNSView(context: Context) -> SpriteView { SpriteView() }
    func updateNSView(_ v: SpriteView, context: Context) {
        guard let i = image() else { return }
        v.bob("\(mark.apps)\(mark.symbol)\(size)\(moving)", image: i, size: size, moving: moving)
    }
}
