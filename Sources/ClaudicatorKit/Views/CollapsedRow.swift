import ClaudicatorCore
import SwiftUI

/// The top strip beside the camera. Compact (collapsed): one glyph per side, barely
/// outside the cutout, plus a symmetric outer slot per side while subagents run (left shows
/// their count, right stays empty for balance). Wide (hover/expanded): status + one-liner
/// left, usage gauges right.
struct CollapsedRow: View {
    let primary: SessionSnapshot?
    let otherCount: Int
    let usage: UsageSnapshot?
    var subagentCount = 0
    let geometry: NotchGeometry
    var compact = false
    var showsSideSlots = false

    private var compactWidth: CGFloat {
        Layout.compactWingWidth - Layout.earRadius + (showsSideSlots ? Layout.compactSlotWidth : 0)
    }

    var body: some View {
        HStack(spacing: 0) {
            if compact {
                HStack(spacing: 0) {
                    if showsSideSlots { subagentSlot.transition(.opacity) }
                    compactLeft.frame(width: Layout.compactWingWidth - Layout.earRadius)
                }
                .frame(width: compactWidth, alignment: .trailing)
            } else {
                leftWing.frame(width: Layout.wingWidth - Layout.earRadius, alignment: .leading)
            }
            Color.clear.frame(width: geometry.notchSize.width)
            if compact {
                compactRight
                    .frame(width: Layout.compactWingWidth - Layout.earRadius)
                    .frame(width: compactWidth, alignment: .leading)
            } else {
                rightWing.frame(width: Layout.wingWidth - Layout.earRadius, alignment: .trailing)
            }
        }
        .padding(.horizontal, Layout.earRadius)
        .frame(height: compact ? geometry.collapsedSize.height : geometry.notchSize.height)
    }

    private var compactLeft: some View {
        Group {
            if let primary {
                StatusIndicator(phase: primary.phase, changedAt: primary.phaseChangedAt, size: Layout.compactGlyphSize)
            }
        }
    }

    /// Outer-left slot: how many subagents are running right now.
    private var subagentSlot: some View {
        Text("\(subagentCount)")
            .font(Theme.slotFont)
            .foregroundStyle(Theme.secondaryText)
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .contentTransition(.numericText())
            .animation(Metrics.fade, value: subagentCount)
            .frame(width: Layout.compactGlyphSize)
            .padding(.leading, Layout.compactGlyphInset)
            .help("\(subagentCount) subagent\(subagentCount == 1 ? "" : "s") running")
    }

    private var compactRight: some View {
        UsageDualRing(usage: usage, size: Layout.compactGlyphSize + 1)
    }

    private var leftWing: some View {
        HStack(spacing: 8) {
            if let primary {
                StatusIndicator(phase: primary.phase, changedAt: primary.phaseChangedAt)
                Text(Self.headline(for: primary))
                    .font(Theme.wingFont)
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                    .animation(Metrics.fade, value: primary.activity)
                if otherCount > 0 {
                    Text("+\(otherCount)")
                        .font(Theme.numberFont)
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
        }
        .padding(.leading, Layout.wingEdgeInset)
        .padding(.trailing, Layout.wingNotchGap)
    }

    private var rightWing: some View {
        HStack(spacing: 8) {
            UsageGauge(label: UsageText.fiveHour, window: usage?.fiveHour)
            UsageGauge(label: UsageText.week, window: usage?.sevenDay)
        }
        .padding(.leading, Layout.wingNotchGap)
        .padding(.trailing, Layout.wingEdgeInset)
    }

    static func headline(for session: SessionSnapshot) -> String {
        switch session.phase {
        case .working: return session.activity ?? "Working"
        case .waiting: return "Needs your input"
        case .done: return "Done"
        case .idle: return "Ready"
        }
    }
}
