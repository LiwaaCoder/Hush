import SwiftUI

@main struct HushPhoneApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var pending: Pairing?
    var body: some Scene {
        WindowGroup {
            Home(link: MacLink.shared)
                #if DEBUG
                .onAppear { if let s = UserDefaults.standard.string(forKey: "hushPair"), let u = URL(string: s), let p = Pairing(url: u) { MacLink.shared.pair(p) } }
                #endif
                .onOpenURL { u in
                    guard let p = Pairing(url: u) else { return }
                    // First pairing is simple; replacing a Mac asks first.
                    if MacLink.shared.pairing == nil { MacLink.shared.pair(p) } else if MacLink.shared.pairing != p { pending = p }
                }
                .confirmationDialog("Pair with a different Mac?", isPresented: .init(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
                    Button("Switch Mac") { if let p = pending { MacLink.shared.pair(p) } }
                }
        }
        .onChange(of: phase) { _, p in if p == .active { MacLink.shared.connect() } else if p == .background { MacLink.shared.disconnect() } }
    }
}

struct Home: View {
    @ObservedObject var link: MacLink
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if link.pairing == nil { welcome }
            else if let f = link.snapshot?.sessions.focus { SessionPage(link: link, session: f, others: link.snapshot!.sessions.filter { $0.id != f.id }) }
            else { quiet }
        }
        .tint(.white)
        .alert("That didn't reach your Mac", isPresented: $link.missed) { Button("OK") {} } message: { Text("It may have been answered already, or your Mac is out of reach.") }
    }
    private var welcome: some View {
        VStack(spacing: 28) {
            Spark(agent: .claude, phase: .working, size: 72)
            VStack(spacing: 8) {
                Text("Hush").font(Look.font(34, .semibold)).foregroundStyle(Look.ink)
                Text("On your Mac, open Hush settings and turn on iPhone. Then scan the code with your Camera.")
                    .font(Look.font(17)).foregroundStyle(Look.soft).multilineTextAlignment(.center)
            }
        }.padding(40)
    }
    private var quiet: some View {
        VStack(spacing: 24) {
            Spark(agent: .codex, phase: .done, size: 56)
            Text(link.connected ? "All quiet" : "Looking for your Mac").font(Look.font(22, .semibold)).foregroundStyle(Look.ink)
            if !link.connected { Button("Forget this Mac") { link.forget() }.font(Look.font(15)).foregroundStyle(Look.soft) }
        }
    }
}

struct SessionPage: View {
    @ObservedObject var link: MacLink
    var session: SessionState
    var others: [SessionState]
    @State private var text = ""
    @State private var picked: Set<String> = []
    private var ask: Ask? { session.ask }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(session.place).lineLimit(1).font(Look.font(15)).foregroundStyle(Look.soft)
                Spacer()
                ForEach(others.prefix(4)) { Spark(agent: $0.agent, avatar: $0.avatar, phase: $0.phase, size: 10) }
                if !link.connected { Image(systemName: "wifi.slash").foregroundStyle(Look.amber).accessibilityLabel("Mac out of reach") }
            }.padding(.top, 12)
            Spacer()
            Spark(agent: session.agent, avatar: session.avatar, phase: session.phase, size: 84).padding(.bottom, 44)
            VStack(spacing: 12) {
                if ask?.kind == .permission { Text("\(session.agent.name) would like to").font(Look.font(17)).foregroundStyle(Look.soft) }
                Text(headline).font(Look.font(28, .semibold)).foregroundStyle(ask?.risk == .risky ? Look.amber : Look.ink)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.7).contentTransition(.opacity)
                if session.phase == .working {
                    Text(session.line).font(Look.font(17)).foregroundStyle(Look.soft)
                    Beads(beads: session.beads, agent: session.agent, live: true, unit: 7).padding(.top, 10)
                }
            }
            if let d = ask?.detail {
                ScrollView { Text(d).font(.system(size: 13, design: ask?.kind == .plan ? .rounded : .monospaced)).foregroundStyle(Look.soft).frame(maxWidth: .infinity, alignment: .leading).padding(14) }
                    .frame(maxHeight: 180).fixedSize(horizontal: false, vertical: d.count < 200)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07))).padding(.top, 24)
            }
            Spacer()
            if let a = ask { answers(a).disabled(link.sending == a.id).opacity(link.sending == a.id ? 0.5 : 1) }
        }
        .padding(.horizontal, 24).padding(.bottom, 12)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: session)
        .onChange(of: ask?.id) { picked = []; text = "" }
    }
    private var headline: String {
        if let a = ask, a.kind != .reply { return a.title }
        return session.phase == .done ? session.line : session.title
    }
    @ViewBuilder private func answers(_ a: Ask) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(a.choices.enumerated()), id: \.element.id) { i, c in
                let hold = c.hold == true || (a.risk == .risky && c.id == "allow")
                let strong = a.multi ? picked.contains(c.id) : hold || c.weight == .primary || (a.kind == .reply && i == 0)
                let label = Text(!hold ? c.label : c.hold == true ? "Hold: \(c.label)" : "Hold to allow").font(Look.font(18, .semibold)).lineLimit(2)
                    .foregroundStyle(strong ? .black.opacity(0.85) : Look.ink)
                    .frame(maxWidth: .infinity, minHeight: 56).padding(.horizontal, 12)
                    .background(RoundedRectangle(cornerRadius: 28).fill(strong ? (hold ? Look.amber : session.agent.tint) : Look.faint))
                if hold {
                    label.onLongPressGesture(minimumDuration: 0.7) { go(a, [c.id]) }.accessibilityAddTraits(.isButton)
                } else {
                    Button { if a.multi { if picked.remove(c.id) == nil { picked.insert(c.id) } } else { go(a, [c.id]) } } label: { label }.buttonStyle(.plain)
                }
            }
            if a.multi {
                Button("Done") { go(a, a.choices.map(\.id).filter(picked.contains)) }.font(Look.font(18, .semibold)).frame(minHeight: 50).disabled(picked.isEmpty)
            }
            if a.kind == .reply || a.kind == .question {
                TextField("", text: $text, prompt: Text("Say something else…").foregroundColor(Look.soft))
                    .font(Look.font(17)).foregroundStyle(Look.ink).submitLabel(.send).padding(.horizontal, 20).frame(height: 52)
                    .background(Capsule().strokeBorder(Look.faint, lineWidth: 1.5))
                    .onSubmit { let t = text; Task { if await link.answer(a.id, [], text: t) { text = "" } } }
            }
        }
    }
    private func go(_ a: Ask, _ c: [String]) { Task { await link.answer(a.id, c) } }
}
