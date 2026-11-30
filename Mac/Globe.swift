import AppKit
import SwiftUI

/// A smooth little planet, turning. Frames are drawn once, then Core Animation plays them.
struct Globe: View {
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hushResting) private var resting
    var body: some View {
        GlobeSprite(size: size, moving: !reduceMotion && !resting).frame(width: size, height: size).accessibilityLabel("Browsing the web")
    }
}

struct GlobeSprite: NSViewRepresentable {
    var size: CGFloat
    var moving: Bool
    func makeNSView(context: Context) -> SpriteView { SpriteView() }
    func updateNSView(_ v: SpriteView, context: Context) {
        let box = CGSize(width: size, height: size)
        let sky = NSColor(srgbRed: 0.45, green: 0.78, blue: 1, alpha: 1)
        v.play("globe\(size)\(moving)", box: box, glow: sky, radius: size * 0.28, fps: 8) {
            let count = moving ? 16 : 1
            return (0..<count).compactMap { Globe.frame(size, Double($0) / Double(count), sky) }
        }
    }
}

extension Globe {
    static func frame(_ size: CGFloat, _ turn: Double, _ sky: NSColor) -> CGImage? {
        SpriteView.draw(CGSize(width: size, height: size)) { c in
            c.setShouldAntialias(true)
            let r = size / 2 - 1.2, m = CGPoint(x: size / 2, y: size / 2)
            let disc = CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)
            c.saveGState()
            c.addEllipse(in: disc); c.clip()
            let colors = [NSColor(srgbRed: 0.36, green: 0.72, blue: 1, alpha: 1).cgColor, NSColor(srgbRed: 0.12, green: 0.34, blue: 0.72, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
                c.drawRadialGradient(g, startCenter: CGPoint(x: m.x - r * 0.35, y: m.y - r * 0.4), startRadius: 0, endCenter: m, endRadius: r * 1.15, options: .drawsAfterEndLocation)
            }
            // land drifting past, foreshortened toward the edges
            c.setFillColor(NSColor(srgbRed: 0.52, green: 0.90, blue: 0.62, alpha: 1).cgColor)
            for (lon, lat, w, h) in [(0.02, -0.45, 0.55, 0.4), (0.06, -0.22, 0.42, 0.36), (0.1, 0.1, 0.22, 0.22), (0.14, 0.36, 0.36, 0.46), (0.16, 0.58, 0.22, 0.34), (0.42, -0.38, 0.4, 0.3), (0.46, 0.02, 0.58, 0.5), (0.5, 0.34, 0.36, 0.4), (0.56, -0.52, 0.6, 0.34), (0.64, -0.3, 0.62, 0.4), (0.7, -0.02, 0.34, 0.34), (0.8, 0.46, 0.42, 0.3), (0.9, -0.62, 0.3, 0.2)] as [(Double, Double, Double, Double)] {
                let a = ((lon + turn).truncatingRemainder(dividingBy: 1) - 0.5) * 2 * .pi
                guard abs(a) < .pi / 2 + 0.3 else { continue }
                let x = sin(max(-1.57, min(1.57, a))) * sqrt(1 - lat * lat), squeeze = max(0.12, cos(a))
                c.addEllipse(in: CGRect(x: m.x + r * (x - w * squeeze / 2), y: m.y + r * (lat - h / 2), width: r * w * squeeze, height: r * h))
            }
            c.fillPath()
            c.restoreGState()
            c.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor); c.setLineWidth(0.8); c.strokeEllipse(in: disc)
            c.setFillColor(NSColor.white.withAlphaComponent(0.55).cgColor)
            c.fillEllipse(in: CGRect(x: m.x - r * 0.55, y: m.y - r * 0.62, width: r * 0.34, height: r * 0.24))
        }
    }
}
