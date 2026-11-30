import SwiftUI

extension AgentKind {
    var tint: Color { self == .claude ? Color(red: 1, green: 0.69, blue: 0.50) : Color(red: 0.56, green: 0.80, blue: 1) }
}

enum Look {
    static let ink = Color.white.opacity(0.94)
    static let soft = Color.white.opacity(0.52)
    static let faint = Color.white.opacity(0.10)
    static let amber = Color(red: 1, green: 0.78, blue: 0.36)
    static let sage = Color(red: 0.62, green: 0.88, blue: 0.70)
    static func font(_ size: CGFloat, _ w: Font.Weight = .medium) -> Font { .system(size: size, weight: w, design: .rounded) }
}

private struct RestingKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Screen asleep or Low Power Mode: hold still.
    var hushResting: Bool { get { self[RestingKey.self] } set { self[RestingKey.self] = newValue } }
}

/// What the island is made of. Always dark enough for the words to stay clear.
enum Backdrop: String, CaseIterable, Identifiable {
    case midnight, match, cocoa, plum, ocean, forest, rose, slate
    var id: String { rawValue }
    var name: String { self == .match ? "Match the character" : rawValue.capitalized }
    func color(_ avatar: Avatar?) -> Color {
        switch self {
        case .midnight: return .black
        case .match:
            let c = [(0.24, 0.12, 0.08), (0.08, 0.17, 0.27), (0.17, 0.13, 0.28), (0.08, 0.20, 0.13), (0.26, 0.11, 0.17), (0.22, 0.17, 0.07)][abs((avatar?.hue ?? 0) % Avatar.hues)]
            return Color(red: c.0, green: c.1, blue: c.2)
        case .cocoa: return Color(red: 0.22, green: 0.14, blue: 0.10)
        case .plum: return Color(red: 0.20, green: 0.11, blue: 0.26)
        case .ocean: return Color(red: 0.06, green: 0.17, blue: 0.27)
        case .forest: return Color(red: 0.07, green: 0.19, blue: 0.14)
        case .rose: return Color(red: 0.26, green: 0.10, blue: 0.16)
        case .slate: return Color(red: 0.17, green: 0.18, blue: 0.21)
        }
    }
}

/// The little living light. Breathes while working, still when done, amber when it needs you.
struct Orb: View {
    var agent: AgentKind
    var phase: Phase
    var size: CGFloat = 10
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var still
    private var color: Color { phase == .asking ? Look.amber : phase == .done ? Look.sage : agent.tint }

    var body: some View {
        if animated && !still && phase != .done {
            TimelineView(.animation(minimumInterval: 1 / 20)) { t in
                let speed = phase == .asking ? 3.6 : 1.9
                dot(0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * speed))
            }
        } else { dot(0.7) }
    }
    private func dot(_ b: Double) -> some View {
        Circle()
            .fill(RadialGradient(colors: [.white.opacity(0.9), color, color.opacity(0.75)], center: .init(x: 0.38, y: 0.32), startRadius: 0, endRadius: size * 0.62))
            .frame(width: size, height: size)
            .scaleEffect(0.86 + 0.14 * b)
            .shadow(color: color.opacity(0.35 + 0.45 * b), radius: size * (0.3 + 0.35 * b))
            .accessibilityLabel("\(agent.name) \(phase.rawValue)")
    }
}

/// The story so far, without words: a dot for looking, a longer bead for shaping, a ring for running.
struct Beads: View {
    var beads: [Bead]
    var agent: AgentKind
    var live: Bool
    var max = 9
    var unit: CGFloat = 4
    var body: some View {
        let shown = Array(beads.suffix(max).enumerated())
        HStack(spacing: unit * 0.8) {
            ForEach(shown, id: \.offset) { i, b in
                let fade = live ? 0.25 + 0.75 * Double(i + 1) / Double(shown.count) : 0.7
                Group {
                    switch b {
                    case .shape: Capsule().fill(agent.tint).frame(width: unit * 2.4, height: unit)
                    case .run: Circle().strokeBorder(agent.tint, lineWidth: unit * 0.3).frame(width: unit * 1.15, height: unit * 1.15)
                    case .ship: Circle().fill(Look.sage).frame(width: unit * 1.15, height: unit * 1.15)
                    default: Circle().fill(agent.tint.opacity(0.7)).frame(width: unit, height: unit)
                    }
                }.opacity(fade)
            }
        }.accessibilityHidden(true)
    }
}

/// The companion in the notch: Claude Code's little critter, or Codex's prompt.
/// Walks while working, waves when it needs you, naps when all is quiet.
struct Spark: View {
    enum Mood { case walking, thinking, typing, looking, waving, happy, napping }
    var agent: AgentKind
    var avatar: Avatar? = nil
    var phase: Phase
    var size: CGFloat = 16
    var animated = true
    var napping = false
    var doing: Doing? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hushResting) private var resting
    private var still: Bool { reduceMotion || resting }
    private var glow: Color { phase == .asking ? Look.amber : phase == .done ? Look.sage : agent.tint }
    private var mood: Mood { napping ? .napping : phase == .asking ? .waving : phase == .done ? .happy : doing == .thinking ? .thinking : doing == .writing || doing == .running ? .typing : doing == .reading || doing == .web ? .looking : .walking }

    private var look: Avatar { avatar ?? .standard(agent) }
    private var moving: Bool { animated && !still && (mood != .happy && mood != .napping) }

    var body: some View {
        Group {
            #if os(macOS)
            // Core Animation plays the frames, so the app itself does no work while it moves.
            if moving {
                Sprite(avatar: look, mood: mood, size: size, glow: NSColor(glow))
                    .frame(width: size * Pixels.aspect(look.character), height: size)
            } else { figure(0.5) }
            #else
            if moving {
                TimelineView(.periodic(from: .now, by: mood == .waving ? 1 / 6 : 1 / 4)) { t in figure(t.date.timeIntervalSinceReferenceDate) }
            } else { figure(0.5) }
            #endif
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(agent.name) \(napping ? "resting" : phase.rawValue)")
    }
    private func figure(_ s: Double) -> some View {
        let step = Int((s * 4).rounded())
        return Pixels(character: look.character, mood: mood, step: step, blink: mood == .napping || s.truncatingRemainder(dividingBy: 3.4) < 0.18)
            .fill(look.color, style: FillStyle(eoFill: false, antialiased: false))
            .frame(width: size * Pixels.aspect(look.character), height: size)
            .offset(y: mood == .waving && step % 2 == 0 ? -size * 0.06 : 0)
            .shadow(color: glow.opacity(napping ? 0 : 0.5), radius: size * 0.28)
    }
}

#if os(macOS)
struct Sprite: NSViewRepresentable {
    var avatar: Avatar
    var mood: Spark.Mood
    var size: CGFloat
    var glow: NSColor
    func makeNSView(context: Context) -> SpriteView { SpriteView() }
    func updateNSView(_ v: SpriteView, context: Context) { v.show("\(avatar)\(mood)\(size)", self) }
}

final class SpriteView: NSView {
    private var key = ""
    private let sprite = CALayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        sprite.magnificationFilter = .nearest
        layer?.addSublayer(sprite)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func draw(_ box: CGSize, _ paint: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(box.width * 2), height: Int(box.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setShouldAntialias(false)
        c.translateBy(x: 0, y: box.height * 2); c.scaleBy(x: 2, y: -2)
        paint(c)
        return c.makeImage()
    }
    func play(_ k: String, box: CGSize, glow: NSColor, radius: CGFloat, fps: Double, _ make: () -> [CGImage]) {
        guard k != key else { return }
        let frames = make()
        guard let first = frames.first else { return }
        key = k
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sprite.frame = CGRect(origin: .zero, size: box)
        sprite.contentsScale = 2
        sprite.contents = first
        sprite.shadowColor = glow.cgColor; sprite.shadowOpacity = 0.55; sprite.shadowRadius = radius; sprite.shadowOffset = .zero
        CATransaction.commit()
        let a = CAKeyframeAnimation(keyPath: "contents")
        a.values = frames; a.calculationMode = .discrete
        a.duration = Double(frames.count) / fps
        a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: 8, preferred: 8)
        sprite.removeAllAnimations()
        sprite.add(a, forKey: "play")
    }
    func bob(_ k: String, image: CGImage, size: CGFloat, moving: Bool) {
        guard k != key else { return }
        key = k
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sprite.magnificationFilter = .linear
        sprite.contentsGravity = .resizeAspect
        sprite.frame = CGRect(x: 0, y: 0, width: size, height: size)
        sprite.contents = image
        sprite.shadowColor = NSColor.white.cgColor; sprite.shadowOpacity = 0.25; sprite.shadowRadius = size * 0.2; sprite.shadowOffset = .zero
        CATransaction.commit()
        sprite.removeAllAnimations()
        guard moving else { return }
        let a = CAKeyframeAnimation(keyPath: "transform.translation.y")
        a.values = [0, 0.8, 1.4, 0.8, 0, -0.4]; a.calculationMode = .discrete
        a.duration = 0.9; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: 8, preferred: 8)
        sprite.add(a, forKey: "bob")
    }
    func show(_ k: String, _ s: Sprite) {
        let w = s.size * Pixels.aspect(s.avatar.character), hop = (s.size * 0.06).rounded(.up)
        let box = CGSize(width: w, height: s.size + hop)
        // thinking sways slowly, typing is quick, waving is lively
        let fps: Double = s.mood == .waving ? 6 : s.mood == .typing ? 7 : s.mood == .thinking ? 2 : s.mood == .looking ? 5 : 4
        play(k, box: box, glow: s.glow, radius: s.size * 0.28, fps: fps) {
            (0..<16).compactMap { n in
                SpriteView.draw(box) { c in
                    let lift = s.mood == .typing || s.mood == .looking ? hop * 0.5 : n % 2 == 0 ? 0 : hop
                    c.addPath(Pixels(character: s.avatar.character, mood: s.mood, step: n, blink: n == 15 || (s.mood == .thinking && n == 6)).path(in: CGRect(x: 0, y: lift, width: w, height: s.size)).cgPath)
                    c.setFillColor(NSColor(s.avatar.color).cgColor)
                    c.fillPath()
                }
            }
        }
    }
}
#endif

extension Avatar {
    static func standard(_ a: AgentKind) -> Avatar { a == .claude ? .init(character: home, hue: 0) : .init(character: .prompt, hue: 1) }
    /// Who greets you by default. Change it in settings.
    static var home: Character_ { UserDefaults.standard.string(forKey: "home").flatMap(Character_.init) ?? .cat }
    static func tone(_ hue: Int) -> Color {
        [Color(red: 0.87, green: 0.48, blue: 0.35), Color(red: 0.56, green: 0.80, blue: 1), Color(red: 0.72, green: 0.62, blue: 1),
         Color(red: 0.55, green: 0.84, blue: 0.62), Color(red: 1, green: 0.62, blue: 0.75), Color(red: 0.98, green: 0.82, blue: 0.45)][abs(hue % hues)]
    }
    var color: Color { Self.tone(hue) }
}

/// Tiny pixel friends. '#': body, 'o': eye, 'L'/'R': alternating feet, 'W': raised only while waving, 'w': lowered otherwise.
struct Pixels: Shape {
    var character: Character_
    var mood: Spark.Mood
    var step: Int
    var blink: Bool
    static func aspect(_ c: Character_) -> CGFloat { c == .critter ? 1.8 : 12 / 10 }

    private var rows: [String] {
        switch character {
        case .critter: return critter
        case .prompt: return ["            ", " ##         ", "  ##        ", "   ##       ", "    ##      ", "   ##       ", "  ##        ", " ##  LLLLL  ", "     LLLLL  ", "            "]
        case .cat: return [" #       #  ", " ##     ##  ", " #########  ", " ##o###o##  ", " #########  ", " #########W ", "  #######  W", "  #######w# ", "  ####### # ", "  LR   LR   "]
        case .ghost: return ["   ######   ", "  ########  ", " ########## ", " ##oo##oo## ", " ##oo##oo## ", "W##########W", "W##########W", " ########## ", " ########## ", " #L#R##L#R# "]
        case .robot: return ["     ##     ", "     ##     ", " ########## ", "W#oo####oo#W", "W#oo####oo#W", " ########## ", "w###    ###w", "w##########w", "  LL    RR  ", "  ##    ##  "]
        case .frog: return ["            ", "  ##    ##  ", " #oo#  #oo# ", " ########## ", "############", "W##      ##W", "W##########W", "  ########  ", "LL########RR", "###  ##  ###"]
        case .duck: return ["    ####    ", "   ###o##   ", "   #########", "#  ######   ", "#########W  ", "#########WW ", " ########   ", "  ######    ", "   L  R     ", "   LL RR    "]
        }
    }
    private var critter: [String] {
        let even = step % 2 == 0
        switch mood {
        case .waving: return [even ? " # ############ # " : "   ############   ", " ####o######o#### ", "   ############   ", "   ############   ", "    # #    # #    "]
        case .typing: return even // little arms tapping away, eyes down
            ? ["   ############   ", "   ############   ", "   ##o######o##   ", " ############## # ", "    # #    # #    "].map { $0 }
            : ["   ############   ", "   ############   ", "   ##o######o##   ", " # ############## ", "    # #    # #    "]
        case .looking: // scanning along the lines
            let eyes = ["   #o######o###   ", "   ##o######o##   ", "   ###o######o#   ", "   ##o######o##   "][step / 2 % 4]
            return ["   ############   ", blink ? "   ############   " : String(eyes.prefix(18)), " ################ ", "   ############   ", "    # #    # #    "]
        case .thinking: // eyes wander up and across
            return [["   ############   ", "   ####o#####o#   "], ["   ############   ", "   #o#####o####   "]][step / 4 % 2] + [" ################ ", "   ############   ", "    # #    # #    "]
        case .napping: return ["   ############   ", "   ############   ", "   ############   ", " ################ ", "    # #    # #    "]
        default: return ["   ############   ", "   ##o######o##   ", " ################ ", "   ############   ", mood == .walking && !even ? "   # #    # #     " : "    # #    # #    "]
        }
    }
    func path(in r: CGRect) -> Path {
        let rows = rows
        let w = r.width / CGFloat(rows[0].count), h = r.height / CGFloat(rows.count)
        let even = step % 2 == 0, moving = mood == .walking || mood == .typing
        func on(_ c: Swift.Character) -> Bool {
            switch c {
            case "#": return true
            case "o": return blink
            case "L": return !moving || even
            case "R": return !moving || !even
            case "W": return mood == .waving && even
            case "w": return !(mood == .waving && even)
            default: return false
            }
        }
        var p = Path()
        for (y, row) in rows.enumerated() {
            var start: Int?
            for (x, c) in (row + " ").enumerated() {
                if on(c) { if start == nil { start = x } }
                else if let s = start { p.addRect(CGRect(x: r.minX + CGFloat(s) * w, y: r.minY + CGFloat(y) * h, width: CGFloat(x - s) * w, height: h + 0.35)); start = nil }
            }
        }
        return p
    }
}
