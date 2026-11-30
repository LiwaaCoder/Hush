import SwiftUI

/// Tiny looping scenes, 13 by 9 pixels. '#': bright, '+': dim.
enum Props {
    static let width = 13, height = 9

    private static func canvas(_ draw: (inout [[Character]]) -> Void) -> [String] {
        var g = [[Character]](repeating: [Character](repeating: " ", count: width), count: height)
        draw(&g)
        return g.map { String($0) }
    }
    private static func put(_ g: inout [[Character]], _ x: Int, _ y: Int, _ w: Int = 1, _ h: Int = 1, _ c: Character = "#") {
        for j in y..<(y + h) where j >= 0 && j < height { for i in x..<(x + w) where i >= 0 && i < width { g[j][i] = c } }
    }
    private static func stamp(_ g: inout [[Character]], _ rows: [String], _ x: Int, _ y: Int) {
        for (j, r) in rows.enumerated() { for (i, c) in r.enumerated() where c != " " { put(&g, x + i, y + j, 1, 1, c) } }
    }

    static func fps(_ d: Doing) -> Double {
        switch d {
        case .thinking: return 4
        case .writing: return 7
        case .running: return 8
        case .shipping: return 5
        case .web: return 7
        default: return 4
        }
    }

    static func frames(_ d: Doing) -> [[String]] {
        switch d {
        case .thinking: // three dots, taking turns to rise
            return (0..<5).map { k in canvas { g in for i in 0..<3 { put(&g, i * 5, k == i ? 2 : 4, 3, 3, k == i ? "#" : "+") } } }
        case .reading: // a page, with one line lit at a time
            return (0..<4).map { k in canvas { g in
                for i in 0..<4 { put(&g, 1, 1 + i * 2, [11, 9, 11, 7][i], 1, i == k ? "#" : "+") }
            } }
        case .writing: // lines of code typing themselves
            let lines = [(0, 1, 7), (2, 3, 9), (2, 5, 6), (0, 7, 4)]
            var out: [[String]] = []
            for n in 0..<lines.count {
                for part in [0.35, 0.7, 1.0] {
                    out.append(canvas { g in
                        for (i, l) in lines.enumerated() where i <= n {
                            let w = i == n ? max(1, Int(Double(l.2) * part)) : l.2
                            put(&g, l.0, l.1, w, 1, i == n ? "#" : "+")
                            if i == n { put(&g, l.0 + w + 1, l.1 - 1, 1, 2) }
                        }
                    })
                }
            }
            return out + [out.last!, out.last!]
        case .running: // a spinner
            let ring = [(6, 0), (9, 1), (10, 4), (9, 7), (6, 8), (3, 7), (2, 4), (3, 1)]
            return (0..<8).map { k in canvas { g in
                for (i, p) in ring.enumerated() { let behind = (k - i + 8) % 8; if behind < 5 { put(&g, p.0, p.1, 1, 1, behind < 2 ? "#" : "+") } }
            } }
        case .testing: // a tick being drawn
            let path = [(2, 4), (3, 5), (4, 6), (5, 7), (6, 6), (7, 5), (8, 4), (9, 3), (10, 2)]
            return [2, 4, 6, 9, 9, 9].map { n in canvas { g in for p in path.prefix(n) { put(&g, p.0, p.1, 2, 1) } } }
        case .web: // a turning globe, with a little searcher circling it
            let orbit = [(0, 4), (1, 1), (4, 0), (8, 0), (11, 1), (12, 4), (11, 7), (8, 8), (4, 8), (1, 7)]
            return (0..<20).map { k in canvas { g in
                stamp(&g, ["  +++++  ", " +     + ", "+       +", "+++++++++", "+       +", " +     + ", "  +++++  "], 2, 1)
                let m = [3, 4, 5, 6, 7, 8, 9][(k / 2) % 7]
                put(&g, m, 2, 1, 5)
                let o = orbit[k % 10]; put(&g, o.0, o.1, 1, 1); put(&g, min(12, o.0 + 1), o.1, 1, 1)
            } }
        case .helping: // two little helpers
            return (0..<2).map { k in canvas { g in
                for (i, x) in [1, 8].enumerated() { let y = (i == k) ? 1 : 3; put(&g, x + 1, y, 2, 2); put(&g, x, y + 3, 4, 2, i == k ? "#" : "+") }
            } }
        case .shipping: // a rocket
            return (0..<4).map { k in canvas { g in
                let y = 1 - [0, 1, 0, 1][k]
                stamp(&g, ["  #  ", " ### ", " # # ", " ### ", "#####", "# # #"], 4, y)
                stamp(&g, k % 2 == 0 ? [" +++ ", "  +  "] : ["  +  ", " + + "], 4, y + 6)
            } }
        case .asking: // a bouncing question
            return (0..<4).map { k in canvas { g in stamp(&g, [" ### ", "#   #", "   # ", "  #  ", "     ", "  #  "], 4, [2, 1, 2, 2][k]) } }
        case .done:
            return [canvas { g in stamp(&g, ["        #", "       # ", "#     #  ", " #   #   ", "  # #    ", "   #     "], 2, 1) }]
        }
    }
}

struct PropShape: Shape {
    var rows: [String]
    var ink: Character
    func path(in r: CGRect) -> Path {
        let w = r.width / CGFloat(Props.width), h = r.height / CGFloat(Props.height)
        var p = Path()
        for (y, row) in rows.enumerated() { for (x, c) in row.enumerated() where c == ink { p.addRect(CGRect(x: r.minX + CGFloat(x) * w, y: r.minY + CGFloat(y) * h, width: w, height: h)) } }
        return p
    }
}

struct Prop: View {
    var doing: Doing
    var color: Color
    var size: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hushResting) private var resting
    var body: some View {
        let w = size * CGFloat(Props.width) / CGFloat(Props.height)
        Group {
            #if os(macOS)
            if !reduceMotion && !resting && doing != .done {
                PropSprite(doing: doing, color: NSColor(color), size: size)
            } else { still }
            #else
            still
            #endif
        }
        .frame(width: w, height: size)
        .accessibilityElement(children: .ignore).accessibilityLabel(doing.rawValue)
    }
    private var still: some View {
        let f = Props.frames(doing).last!
        return ZStack {
            PropShape(rows: f, ink: "+").fill(color.opacity(0.4), style: FillStyle(antialiased: false))
            PropShape(rows: f, ink: "#").fill(color, style: FillStyle(antialiased: false))
        }
    }
}

#if os(macOS)
struct PropSprite: NSViewRepresentable {
    var doing: Doing
    var color: NSColor
    var size: CGFloat
    func makeNSView(context: Context) -> SpriteView { SpriteView() }
    func updateNSView(_ v: SpriteView, context: Context) {
        let box = CGSize(width: size * CGFloat(Props.width) / CGFloat(Props.height), height: size)
        v.play("\(doing)\(size)\(color)", box: box, glow: color, radius: size * 0.2, fps: Props.fps(doing)) {
            Props.frames(doing).compactMap { rows in
                SpriteView.draw(box) { c in
                    for (ink, alpha) in [(Character("+"), 0.4), (Character("#"), 1.0)] {
                        c.addPath(PropShape(rows: rows, ink: ink).path(in: CGRect(origin: .zero, size: box)).cgPath)
                        c.setFillColor(color.withAlphaComponent(alpha).cgColor); c.fillPath()
                    }
                }
            }
        }
    }
}
#endif
