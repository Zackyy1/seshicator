import ClaudicatorCore
import SwiftUI

/// Hover strip: start a focus, or while one runs, its live state plus Info / End.
struct FocusBar: View {
    let focus: FocusStore
    let now: Date
    var showInfo: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            if let current = focus.current {
                FocusDot()
                status(current)
                Spacer(minLength: 8)
                PillButton(title: "Info", systemImage: "info.circle", action: showInfo)
                PillButton(title: "End", systemImage: "stop.fill", action: focus.stop)
            } else {
                Text("Nudges you every \(FocusText.interval(focus.settings.nudgeInterval)) while Claude waits on you")
                    .font(Theme.metaFont)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                Spacer(minLength: 8)
                PillButton(title: "Start focus", systemImage: "play.fill", isProminent: true, action: focus.start)
            }
        }
        .frame(height: PillButton.height)
    }

    @ViewBuilder
    private func status(_ current: FocusSession) -> some View {
        HStack(spacing: 8) {
            Text("Focus \(DurationFormatter.short(current.duration(now: now)))")
                .foregroundStyle(Theme.primaryText)
            if let since = current.needsYouSince {
                Text("Claude waiting on you \(DurationFormatter.short(now.timeIntervalSince(since)))")
                    .foregroundStyle(Theme.claude)
            } else {
                Text(FocusText.summary(current)).foregroundStyle(Theme.tertiaryText)
            }
        }
        .font(Theme.numberFont)
        .lineLimit(1)
    }
}

/// Expanded panel: the running (or last) focus at a glance.
struct FocusCard: View {
    let focus: FocusStore
    let now: Date

    var body: some View {
        let shown = focus.current ?? focus.lastEnded
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if focus.isActive { FocusDot() }
                Text(title(shown))
                    .font(Theme.titleFont)
                    .foregroundStyle(Theme.primaryText)
                Spacer(minLength: 8)
                if focus.isActive {
                    PillButton(title: "End focus", systemImage: "stop.fill", action: focus.stop)
                } else {
                    PillButton(title: "Start focus", systemImage: "play.fill", isProminent: true, action: focus.start)
                }
            }
            if let shown { stats(shown) }
        }
        .padding(Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground(isHighlighted: focus.isActive))
    }

    private func title(_ shown: FocusSession?) -> String {
        guard let shown else { return "Focus" }
        let duration = DurationFormatter.short(shown.duration(now: now))
        guard let ended = shown.endedAt else { return "Focus · \(duration)" }
        return "Last focus · \(duration), ended \(DurationFormatter.short(now.timeIntervalSince(ended))) ago"
    }

    private func stats(_ session: FocusSession) -> some View {
        HStack(alignment: .top, spacing: 24) {
            Stat(label: "Claude busy", value: session.busyShare.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
            Stat(label: "Turns finished", value: "\(session.turnsCompleted)")
            Stat(label: "Avg hand-back", value: session.averageHandoff.map(DurationFormatter.short) ?? "–")
            Stat(label: "Nudges", value: "\(session.nudgeCount)")
        }
    }
}

private struct Stat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(Theme.figureFont)
                .foregroundStyle(Theme.primaryText)
                .contentTransition(.numericText())
            Text(label)
                .font(Theme.metaFont)
                .foregroundStyle(Theme.tertiaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Steady Claude-orange dot marking a running focus.
struct FocusDot: View {
    var body: some View {
        Circle().fill(Theme.claude).frame(width: 6, height: 6)
    }
}

struct PillButton: View {
    static let height: CGFloat = 24

    let title: String
    let systemImage: String
    var isProminent = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(PillLabelStyle())
                .font(Theme.metaFont.weight(.medium))
                .foregroundStyle(isProminent ? Theme.onAccent : (isHovered ? Theme.primaryText : Theme.secondaryText))
                .padding(.horizontal, 12)
                .frame(height: Self.height)
                .background(Capsule().fill(fill))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(Metrics.fade, value: isHovered)
    }

    private var fill: Color {
        if isProminent { return isHovered ? Theme.claude : Theme.claude.opacity(0.88) }
        return isHovered ? Theme.primaryText.opacity(0.14) : Theme.track
    }
}

private struct PillLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 9, weight: .semibold))
            configuration.title
        }
    }
}

/// Card surface shared by session cards and the focus card.
struct CardBackground: View {
    var isHighlighted = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        let top = isHighlighted ? Theme.claude.opacity(0.35) : Theme.primaryText.opacity(0.12)
        shape
            .fill(LinearGradient(colors: [Theme.cardTop, Theme.cardBottom], startPoint: .top, endPoint: .bottom))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [top, Theme.primaryText.opacity(0.04)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
    }
}

enum FocusText {
    /// "Busy 78% · 3 turns"
    static func summary(_ session: FocusSession) -> String {
        let busy = session.busyShare.map { "busy \(Int(($0 * 100).rounded()))%" }
        let turns = "\(session.turnsCompleted) turn\(session.turnsCompleted == 1 ? "" : "s")"
        return [busy, turns].compactMap { $0 }.joined(separator: " · ")
    }

    /// 30 → "30s", 60 → "1m", 120 → "2m"
    static func interval(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds)
        return whole % 60 == 0 ? "\(whole / 60)m" : "\(whole)s"
    }
}
