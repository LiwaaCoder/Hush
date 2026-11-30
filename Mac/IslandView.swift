import SwiftUI

/// Hangs from the top edge like the notch itself: flared shoulders, soft bottom corners.
struct NotchShape: Shape {
    var shoulder: CGFloat
    var corner: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(shoulder, corner) } set { shoulder = newValue.first; corner = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let s = min(shoulder, r.height / 2), c = min(corner, r.height / 2)
        p.move(to: .init(x: r.minX, y: r.minY))
        p.addQuadCurve(to: .init(x: r.minX + s, y: r.minY + s), control: .init(x: r.minX + s, y: r.minY))
        p.addLine(to: .init(x: r.minX + s, y: r.maxY - c))
        p.addQuadCurve(to: .init(x: r.minX + s + c, y: r.maxY), control: .init(x: r.minX + s, y: r.maxY))
        p.addLine(to: .init(x: r.maxX - s - c, y: r.maxY))
        p.addQuadCurve(to: .init(x: r.maxX - s, y: r.maxY - c), control: .init(x: r.maxX - s, y: r.maxY))
        p.addLine(to: .init(x: r.maxX - s, y: r.minY + s))
        p.addQuadCurve(to: .init(x: r.maxX, y: r.minY), control: .init(x: r.maxX - s, y: r.minY))
        p.closeSubpath()
        return p
    }
}

@MainActor final class IslandModel: ObservableObject {
    @Published var hovering = false
    @Published var notch = CGSize(width: 185, height: 32)
    @Published var size: CGSize = .zero
    /// Sessions you clicked away; they stay tucked until their next task.
    @Published var tucked: Set<String> = []
    @Published var resting = false
    @Published var selected: String?
    @Published var choosing: String?
    var typing = false
}

struct IslandView: View {
    @ObservedObject var store: Store
    @ObservedObject var model: IslandModel
    @ObservedObject private var prefs = Prefs.shared
    var openSettings: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var still

    private var focus: SessionState? {
        if let s = store.sessions.first(where: { $0.id == model.selected }) { return s }
        // Whoever just spoke steps forward, but never over a question or under your pointer.
        if !model.hovering, store.focus?.phase != .asking, let s = speaker { return s }
        return store.focus
    }
    private var speaker: SessionState? {
        guard prefs.notes, let n = store.note else { return nil }
        return store.sessions.first { $0.id == n.session && $0.phase == .working && $0.note != nil }
    }
    private var saying: String? {
        guard let f = focus, !open, !live, let s = speaker, s.id == f.id else { return nil }
        return f.note
    }
    private var open: Bool {
        guard focus != nil else { return false }
        // Notch-sized until you hover; only a real question may open it.
        return model.hovering || (prefs.pop && store.sessions.contains { $0.ask != nil && $0.ask?.kind != .reply })
    }
    private let shoulder: CGFloat = 5
    private let wing: CGFloat = 32
    private func act(_ f: SessionState) -> Doing { f.phase == .asking ? .asking : f.phase == .done ? .done : f.doing ?? .thinking }
    private func actColor(_ f: SessionState) -> Color { f.phase == .asking ? Look.amber : f.phase == .done ? Look.sage : Look.ink.opacity(0.9) }
    private func key(_ f: SessionState) -> String { "\(f.id)@\(f.started)" }
    private var live: Bool {
        guard let f = focus, !open else { return false }
        return prefs.stay && f.phase == .working && !model.tucked.contains(key(f))
    }
    private var peek: Store.Peek? {
        guard let f = focus, !open, !live, saying == nil, f.phase == .working, let p = store.peek, p.session == f.id else { return nil }
        return p
    }
    private var peeking: Bool { peek != nil || saying != nil }
    private var corner: CGFloat { open ? 30 : live || peeking ? 20 : 11 }

    var body: some View {
        VStack(spacing: 0) {
            content
                .background(backdrop)
                .clipShape(NotchShape(shoulder: shoulder, corner: corner))
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { model.size = $0 }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(still ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.82), value: open)
        .animation(still ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.84), value: live)
        .animation(still ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.86), value: peeking)
        .animation(still ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.86), value: saying)
        .animation(still ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: store.sessions)
        .environment(\.colorScheme, .dark)
        .environment(\.hushResting, model.resting)
    }

    @ViewBuilder private var content: some View {
        if let f = focus {
            VStack(spacing: 0) {
                wings(f)
                if let t = saying {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.project).font(Look.font(11)).foregroundStyle(Look.soft).lineLimit(1)
                        NoteText(text: t, lines: 6)
                    }
                    .padding(.horizontal, 20).padding(.top, 3).padding(.bottom, 14).transition(.opacity)
                }
                if let p = peek {
                    CodeGlimpse(snippet: p.snippet, tint: f.agent.tint, rows: 5, bare: true).id(p.snippet)
                        .padding(.horizontal, 18).padding(.top, 2).padding(.bottom, 13).transition(.opacity)
                }
                if live { liveStrip(f).transition(.opacity.combined(with: .offset(y: -6))) }
                if open {
                    card(f).transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)).combined(with: .offset(y: -6)))
                }
            }
            .frame(width: open ? 420 : live ? 350 : peeking ? 340 : model.notch.width + 2 * wing + 2 * shoulder)
        } else {
            // Nothing running: the critter simply naps beside the notch.
            HStack(spacing: 0) {
                Spark(agent: .claude, phase: .done, size: 12, animated: false, napping: true).opacity(0.75).frame(maxWidth: .infinity)
                Color.clear.frame(width: model.notch.width)
                Color.clear.frame(maxWidth: .infinity)
            }
            .padding(.horizontal, shoulder)
            .frame(width: model.notch.width + 2 * wing + 2 * shoulder, height: model.notch.height)
        }
    }

    /// Open while working: what it's doing, and a glimpse of the code.
    private func liveStrip(_ f: SessionState) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(f.line).font(Look.font(13, .semibold)).foregroundStyle(Look.ink).lineLimit(1).contentTransition(.opacity)
                Spacer(minLength: 6)
                Beads(beads: f.beads, agent: f.agent, live: true, max: 6)
            }
            if prefs.notes, let t = f.note { NoteText(text: t, lines: 4) }
            if prefs.code, let s = f.snippet { CodeGlimpse(snippet: s, tint: f.agent.tint) }
        }
        .padding(.horizontal, 24).padding(.top, 5).padding(.bottom, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Black where it meets the real notch, then the colour melts in.
    private var backdrop: some View {
        GeometryReader { g in
            let tint = open || live || peeking ? prefs.backdrop.color(focus?.avatar) : .black
            let top = min(1, model.notch.height / max(g.size.height, 1))
            NotchShape(shoulder: shoulder, corner: corner)
                .fill(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: top * 0.9),
                                             .init(color: tint, location: min(1, top + 0.55 * (1 - top))), .init(color: tint, location: 1)], startPoint: .top, endPoint: .bottom))
        }
        .animation(.easeInOut(duration: 0.3), value: prefs.backdrop)
    }

    /// The tool's icon while it's using one, otherwise the little scene.
    @ViewBuilder private func scene(_ f: SessionState, _ size: CGFloat) -> some View {
        if f.phase == .working, let t = f.tool { ToolIcon(mark: t, size: size + 2).transition(.scale.combined(with: .opacity)) }
        else if act(f) == .web { Globe(size: size + 3).transition(.scale.combined(with: .opacity)) }
        else { Prop(doing: act(f), color: actColor(f), size: size - 2).transition(.opacity) }
    }

    private func wings(_ f: SessionState) -> some View {
        HStack(spacing: 0) {
            let others = store.sessions.filter { $0.id != f.id }
            HStack(spacing: 7) {
                VStack(spacing: 2.5) {
                    Button { withAnimation(.snappy) { model.choosing = model.choosing == f.id ? nil : f.id } } label: {
                        Spark(agent: f.agent, avatar: f.avatar, phase: f.phase, size: open || live ? 16 : 13, doing: f.doing).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Choose a character")
                    if !open, !live, !others.isEmpty {
                        HStack(spacing: 2.5) { ForEach(others.prefix(4)) { s in Circle().fill(s.phase == .asking ? Look.amber : (s.avatar ?? .standard(s.agent)).color).frame(width: 3, height: 3) } }
                    }
                }
                if open || live {
                    scene(f, 14).padding(.leading, 3)
                    if f.phase == .working, f.tool != nil, act(f) != .web { Prop(doing: act(f), color: actColor(f), size: 11) }
                }
                if live { ForEach(others.prefix(1)) { Spark(agent: $0.agent, avatar: $0.avatar, phase: $0.phase, size: 10) } }
            }
            .frame(maxWidth: .infinity, alignment: open || live ? .leading : .center)
            .padding(.leading, open || live ? 22 : shoulder)
            Color.clear.frame(width: model.notch.width)
            HStack(spacing: 10) {
                if open && model.hovering && f.phase == .working && prefs.stay {
                    let tucked = model.tucked.contains(key(f))
                    Button { if model.tucked.remove(key(f)) == nil { model.tucked.insert(key(f)) } } label: {
                        Image(systemName: tucked ? "pin" : "pin.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.soft).frame(width: 22, height: 20).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(tucked ? "Keep open" : "Tuck away").accessibilityLabel(tucked ? "Keep open" : "Tuck away")
                }
                if open && model.hovering {
                    Button(action: openSettings) { Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.soft).frame(width: 24, height: 20).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Settings")
                }
                if open || live { Text(elapsed(f)).font(Look.font(11)).foregroundStyle(Look.soft).monospacedDigit() }
                else { scene(f, 14) }
            }
            .frame(maxWidth: .infinity, alignment: open || live ? .trailing : .center)
            .padding(.trailing, open || live ? 24 : shoulder)
        }
        .frame(height: model.notch.height)
    }

    private func elapsed(_ f: SessionState) -> String {
        let s = Int(Date().timeIntervalSince1970 - f.started)
        return s < 60 ? "now" : s < 3600 ? "\(s / 60)m" : "\(s / 3600)h"
    }

    private func card(_ f: SessionState) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let a = f.ask, a.kind != .reply {
                AskCard(session: f, ask: a, store: store, model: model).id(a.id)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(f.phase == .done ? f.line : f.title)
                            .font(Look.font(17, .semibold)).foregroundStyle(Look.ink).lineLimit(2)
                            .contentTransition(.opacity)
                        HStack(spacing: 8) {
                            Text(f.phase == .done ? done(f) : f.line).font(Look.font(13)).foregroundStyle(Look.soft).lineLimit(1)
                            if f.phase == .working { Beads(beads: f.beads, agent: f.agent, live: true) }
                        }
                    }
                    Spacer(minLength: 8)
                }
                if f.phase == .working, prefs.notes, let t = f.note { NoteText(text: t, lines: 6) }
                if f.phase == .working, prefs.code, let s = f.snippet { CodeGlimpse(snippet: s, tint: f.agent.tint) }
                if let a = f.ask { ReplyRow(ask: a, agent: f.agent, store: store, model: model).id(a.id) }
            }
            if model.choosing == f.id { CharacterPicker(session: f, store: store) }
            if model.hovering || store.sessions.count > 1 { Roster(store: store, model: model, shown: f) }
        }
        .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func done(_ f: SessionState) -> String {
        f.files == 0 ? "All done" : "\(f.files) file\(f.files == 1 ? "" : "s") touched"
    }
}

/// What it said between two steps, in its own words.
struct NoteText: View {
    var text: String
    var lines: Int
    var body: some View {
        Text(verbatim: text).font(Look.font(13)).foregroundStyle(Look.ink).lineLimit(lines).lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).contentTransition(.opacity)
    }
}

/// The real lines as they land, typed out fast, then left still.
struct CodeGlimpse: View {
    var snippet: Snippet
    var tint: Color
    var rows = 5
    var bare = false
    @State private var began = Date()
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hushResting) private var resting
    private var total: Int { snippet.lines.reduce(0) { $0 + $1.text.count + 1 } }
    private var seconds: Double { min(2.4, max(0.5, Double(total) / 190)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(snippet.name).foregroundStyle(Look.soft).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if snippet.added > 0 { Text("+\(snippet.added)").foregroundStyle(Look.sage) }
                if snippet.removed > 0 { Text("−\(snippet.removed)").foregroundStyle(Self.rose) }
            }.font(Look.font(11))
            Group {
                if finished || reduceMotion || resting { lines(total) }
                else { TimelineView(.periodic(from: began, by: 1 / 12)) { t in lines(Int(Double(total) * t.date.timeIntervalSince(began) / seconds)) } }
            }
        }
        .padding(.horizontal, bare ? 0 : 11).padding(.vertical, bare ? 0 : 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(bare ? 0 : 0.06)))
        .task(id: snippet) {
            began = .now; finished = false
            try? await Task.sleep(for: .seconds(seconds + 0.1))
            if !Task.isCancelled { finished = true }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Code in \(snippet.name)")
    }
    private static let rose = Color(red: 1, green: 0.6, blue: 0.58)

    private func lines(_ typed: Int) -> some View {
        var left = max(1, typed)
        var shown: [(Int, CodeLine, Bool)] = []
        for (i, l) in snippet.lines.enumerated() where left > 0 {
            shown.append((i, CodeLine(text: String(l.text.prefix(left)), kind: l.kind), left <= l.text.count))
            left -= l.text.count + 1
        }
        let fixed = min(rows, snippet.lines.count)
        let visible = Array(shown.suffix(rows))
        return VStack(alignment: .leading, spacing: snippet.lines.first?.kind == .search ? 0 : 2) {
            ForEach(0..<fixed, id: \.self) { n in
                HStack(spacing: 6) {
                    if n < visible.count, visible[n].1.kind == .search {
                        let (_, l, typing) = visible[n]
                        HStack(spacing: 7) {
                            Globe(size: 15)
                            (Text(l.text) + Text(typing ? "▍" : "").foregroundColor(tint)).font(Look.font(12)).foregroundStyle(Look.ink)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 11).frame(height: 27).background(Capsule().fill(Look.faint))
                    } else if n < visible.count {
                        let (_, l, typing) = visible[n]
                        Text(l.kind == .add ? "+" : l.kind == .remove ? "−" : l.kind == .command ? "$" : " ")
                            .foregroundStyle(l.kind == .add ? Look.sage : l.kind == .remove ? Self.rose : tint)
                        (Text(l.kind == .add || l.kind == .command ? paint(l.text) : AttributedString(l.text)) + Text(typing ? "▍" : "").foregroundColor(tint))
                            .foregroundStyle(l.kind == .remove ? Self.rose.opacity(0.75) : Look.soft)
                            .strikethrough(l.kind == .remove, color: Self.rose.opacity(0.5))
                    } else { Text(" ") }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11, design: .monospaced)).lineLimit(1)
            }
        }
    }
    private static let rules: [(NSRegularExpression, Int)] = [
        ("\\b(func|function|let|var|const|return|if|else|for|while|import|from|export|default|class|struct|enum|def|async|await|try|guard|switch|case|new|public|private|static|some|type|interface|in|true|false|nil|null|None)\\b", 0),
        ("\\b\\d+(\\.\\d+)?\\b", 1),
        ("\"[^\"]*\"?|'[^']*'|`[^`]*`?", 2),
        ("^\\s*(//|#(?!\\w)|\\*).*|\\s//\\s.*", 3),
    ].compactMap { p, n in (try? NSRegularExpression(pattern: p)).map { ($0, n) } }
    @MainActor private static var painted: [String: AttributedString] = [:]

    private func paint(_ l: String) -> AttributedString {
        let key = "\(tint.hashValue)" + l
        if let a = Self.painted[key] { return a }
        var a = AttributedString(l)
        a.foregroundColor = Color.white.opacity(0.74)
        let tones = [tint, Look.amber, Look.sage, Look.soft]
        for (re, n) in Self.rules {
            for m in re.matches(in: l, range: NSRange(l.startIndex..., in: l)) {
                if let s = Range(m.range, in: l), let x = Range(s, in: a) { a[x].foregroundColor = tones[n] }
            }
        }
        if Self.painted.count > 300 { Self.painted.removeAll() }
        Self.painted[key] = a
        return a
    }
}

/// Everyone who's working. Hover to see where they are, click to look closer.
struct Roster: View {
    @ObservedObject var store: Store
    @ObservedObject var model: IslandModel
    var shown: SessionState
    @State private var over: String?
    private var named: SessionState { store.sessions.first { $0.id == over } ?? shown }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if store.sessions.count > 1 {
                HStack(spacing: 6) {
                    ForEach(store.sessions.prefix(7)) { s in
                        Button { withAnimation(.snappy) { model.selected = s.id; model.choosing = nil } } label: {
                            Spark(agent: s.agent, avatar: s.avatar, phase: s.phase, size: 14)
                                .frame(width: 40, height: 32)
                                .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(s.id == shown.id ? 0.13 : over == s.id ? 0.09 : 0)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(Press())
                        .onHover { inside in if inside { over = s.id } else if over == s.id { over = nil } }
                        .accessibilityLabel("\(s.place), \(s.line)")
                    }
                    if store.sessions.count > 7 { Text("+\(store.sessions.count - 7)").font(Look.font(12)).foregroundStyle(Look.soft) }
                }.padding(.leading, -6)
            }
            HStack(spacing: 8) {
                Text(named.place).font(Look.font(12)).foregroundStyle(Look.soft).lineLimit(1).truncationMode(.middle).contentTransition(.opacity)
                Spacer(minLength: 4)
                if store.canReveal(named.id) {
                    Button { store.reveal(named.id) } label: { Image(systemName: "arrow.up.forward").font(.system(size: 11, weight: .bold)).foregroundStyle(Look.soft).frame(width: 24, height: 18).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help("Go there").accessibilityLabel("Go to \(named.place)")
                }
            }
        }
    }
}

struct CharacterPicker: View {
    var session: SessionState
    @ObservedObject var store: Store
    private var now: Avatar { session.avatar ?? .standard(session.agent) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(Character_.allCases) { c in
                    Button { store.choose(Avatar(character: c, hue: now.hue), for: session.id) } label: {
                        Spark(agent: session.agent, avatar: Avatar(character: c, hue: now.hue), phase: .done, size: 18, animated: false)
                            .frame(width: 46, height: 38)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(c == now.character ? 0.15 : 0.05)))
                    }.buttonStyle(Press()).accessibilityLabel(c.rawValue)
                }
            }
            HStack(spacing: 10) {
                ForEach(0..<Avatar.hues, id: \.self) { h in
                    Button { store.choose(Avatar(character: now.character, hue: h), for: session.id) } label: {
                        Circle().fill(Avatar.tone(h)).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(.white.opacity(h == now.hue ? 0.95 : 0), lineWidth: 2).padding(-3)).padding(4).contentShape(Rectangle())
                    }.buttonStyle(Press()).accessibilityLabel("Colour \(h + 1)")
                }
            }
        }
    }
}

struct AskCard: View {
    var session: SessionState
    var ask: Ask
    @ObservedObject var store: Store
    var model: IslandModel
    @State private var peek = false
    @State private var picked: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    if ask.kind == .permission {
                        Text("\(session.agent.name) would like to").font(Look.font(13)).foregroundStyle(Look.soft)
                    }
                    Text(ask.title).font(Look.font(18, .semibold)).foregroundStyle(ask.risk == .risky ? Look.amber : Look.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if ask.detail != nil && !forced {
                    icon(peek ? "chevron.up" : "chevron.down", "Show details") { withAnimation(.snappy) { peek.toggle() } }
                }
                icon("xmark", "Answer in \(session.agent.name) instead") { store.drop(ask.id) }
            }
            if let d = ask.detail, peek || forced {
                ScrollView {
                    Text(d).font(.system(size: 11.5, design: ask.kind == .plan ? .rounded : .monospaced)).foregroundStyle(Look.soft)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                .frame(height: min(130, 24 + CGFloat(max(d.components(separatedBy: "\n").count, d.count / 44 + 1)) * 15))
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            }
            Flow(spacing: 8) {
                ForEach(ask.choices) { c in
                    if ask.multi {
                        Pill(label: c.label, weight: picked.contains(c.id) ? .primary : .plain, tint: session.agent.tint) {
                            if picked.remove(c.id) == nil { picked.insert(c.id) }
                        }
                    } else if ask.risk == .risky && c.id == "allow" {
                        HoldPill(label: "Hold to allow") { store.answer(ask.id, choices: [c.id]) }
                    } else {
                        Pill(label: c.label, weight: c.weight, tint: session.agent.tint) { store.answer(ask.id, choices: [c.id]) }
                    }
                }
                if ask.multi && !picked.isEmpty {
                    Pill(label: "Done", weight: .quiet, tint: session.agent.tint) {
                        store.answer(ask.id, choices: ask.choices.map(\.id).filter(picked.contains))
                    }
                }
            }
        }
    }
    /// If it isn't plainly safe, you always see exactly what you're approving.
    private var forced: Bool { ask.kind == .permission && ask.risk != .calm }
    private func icon(_ n: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: n).font(.system(size: 11, weight: .bold)).foregroundStyle(Look.soft).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct ReplyRow: View {
    var ask: Ask
    var agent: AgentKind
    @ObservedObject var store: Store
    @ObservedObject var model: IslandModel
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Flow(spacing: 8) {
                ForEach(Array(ask.choices.enumerated()), id: \.element.id) { i, c in
                    if c.hold == true { HoldPill(label: c.label) { store.answer(ask.id, choices: [c.id]) }.help("Press and hold") }
                    else { Pill(label: c.label, weight: i == 0 ? .primary : .plain, tint: agent.tint) { store.answer(ask.id, choices: [c.id]) } }
                }
            }
            if model.hovering || focused {
                TextField("Say something else…", text: $text)
                    .textFieldStyle(.plain).font(Look.font(13)).foregroundStyle(Look.ink)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(Capsule().fill(Look.faint))
                    .focused($focused)
                    .onChange(of: focused) { _, f in model.typing = f }
                    .onSubmit { if store.answer(ask.id, choices: [], text: text) { text = "" } }
            }
        }
        .onDisappear { model.typing = false }
    }
}

struct Pill: View {
    var label: String
    var weight: Choice.Weight
    var tint: Color
    var go: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: go) {
            Text(label).font(Look.font(13, .semibold)).lineLimit(1)
                .foregroundStyle(weight == .primary ? Color.black.opacity(0.85) : weight == .quiet ? Look.soft : Look.ink)
                .padding(.horizontal, 15).frame(height: 32)
                .background(Capsule().fill(weight == .primary ? tint.opacity(over ? 1 : 0.92) : Color.white.opacity(over ? 0.18 : weight == .quiet ? 0.05 : 0.11)))
                .contentShape(Capsule())
        }
        .buttonStyle(Press()).onHover { over = $0 }
    }
}
struct Press: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { c.label.scaleEffect(c.isPressed ? 0.95 : 1).animation(.snappy(duration: 0.15), value: c.isPressed) }
}

/// Anything that deletes, deploys or overwrites takes a deliberate press.
struct HoldPill: View {
    var label: String
    var go: () -> Void
    @State private var fill = 0.0
    var body: some View {
        Text(label).font(Look.font(13, .semibold)).foregroundStyle(fill > 0.5 ? .black.opacity(0.85) : Look.amber)
            .padding(.horizontal, 15).frame(height: 32)
            .background(GeometryReader { g in
                Capsule().fill(Look.amber.opacity(0.18))
                Rectangle().fill(Look.amber).frame(width: g.size.width * fill)
            }.clipShape(Capsule()))
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: 0.7, perform: go) { down in
                withAnimation(down ? .linear(duration: 0.7) : .easeOut(duration: 0.2)) { fill = down ? 1 : 0 }
            }
            .accessibilityAddTraits(.isButton).accessibilityHint("Press and hold")
            // VoiceOver can't hold, so it may activate directly; nothing else can.
            .accessibilityAction { if NSWorkspace.shared.isVoiceOverEnabled { go() } }
    }
}

struct Flow: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 360, subviews).1 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, f) in place(b.width, subviews).0.enumerated() {
            subviews[i].place(at: .init(x: b.minX + f.minX, y: b.minY + f.minY), proposal: .init(f.size))
        }
    }
    private func place(_ width: CGFloat, _ v: Subviews) -> ([CGRect], CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, w: CGFloat = 0
        let frames = v.map { s -> CGRect in
            let ideal = s.sizeThatFits(.unspecified)
            let size = CGSize(width: min(ideal.width, width), height: ideal.height)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            let f = CGRect(origin: .init(x: x, y: y), size: size)
            x += size.width + spacing; row = max(row, size.height); w = max(w, f.maxX)
            return f
        }
        return (frames, CGSize(width: w, height: y + row))
    }
}
