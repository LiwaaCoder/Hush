import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main struct HushLiveBundle: WidgetBundle { var body: some Widget { HushLive() } }

struct HushLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HushAttributes.self) { c in
            Panel(s: c.state).padding(18).activityBackgroundTint(.black).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            let s = c.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Spark(agent: s.agent, avatar: s.avatar, phase: s.phase, size: 18, animated: false).padding(.leading, 8).padding(.top, 6) }
                DynamicIslandExpandedRegion(.trailing) { Beads(beads: s.beads, agent: s.agent, live: s.phase == .working, max: 4).padding(.trailing, 8).padding(.top, 10) }
                DynamicIslandExpandedRegion(.bottom) { Panel(s: s, orb: false).padding(.horizontal, 4) }
            } compactLeading: {
                Spark(agent: s.agent, avatar: s.avatar, phase: s.phase, size: 14, animated: false).padding(.leading, 2)
            } compactTrailing: {
                if s.phase == .asking { Image(systemName: "hand.raised.fill").foregroundStyle(Look.amber).font(.system(size: 13)) }
                else if s.phase == .done { Image(systemName: "checkmark").foregroundStyle(Look.sage).font(.system(size: 13, weight: .bold)) }
                else { Beads(beads: s.beads, agent: s.agent, live: true, max: 3) }
            } minimal: { Spark(agent: s.agent, avatar: s.avatar, phase: s.phase, size: 14, animated: false) }
            .keylineTint(s.phase == .asking ? Look.amber : s.agent.tint)
        }
    }
}

struct Panel: View {
    var s: HushAttributes.ContentState
    var orb = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if orb { Spark(agent: s.agent, avatar: s.avatar, phase: s.phase, size: 20, animated: false) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.askTitle ?? (s.phase == .done ? s.line : s.title)).font(Look.font(17, .semibold)).foregroundStyle(Look.ink).lineLimit(2)
                    if s.phase == .working { Text(s.line).font(Look.font(14)).foregroundStyle(Look.soft).lineLimit(1) }
                    if s.more { Text("Tap to look").font(Look.font(14)).foregroundStyle(Look.amber) }
                }
                Spacer(minLength: 0)
                if orb && s.phase == .working { Beads(beads: s.beads, agent: s.agent, live: true, max: 6) }
            }
            if let ask = s.askID, !s.buttons.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(s.buttons.enumerated()), id: \.element.id) { i, b in
                        Button(intent: AnswerIntent(ask: ask, choice: b.id)) {
                            Text(b.label).font(Look.font(15, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                .foregroundStyle(i == 0 ? .black.opacity(0.85) : Look.ink).frame(maxWidth: .infinity, minHeight: 38).padding(.horizontal, 6)
                                .background(Capsule().fill(i == 0 ? s.agent.tint : Color.white.opacity(0.14)))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
