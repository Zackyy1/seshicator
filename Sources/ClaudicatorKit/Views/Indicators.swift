import ClaudicatorCore
import SwiftUI

/// Small glyph for a session's phase: orange spinner while working, pulsing mark while
/// blocked on you (the one looping state, since it is live), a check when finished.
struct StatusIndicator: View {
    let phase: Phase
    var changedAt: Date = .distantPast
    var size: CGFloat = 12

    var body: some View {
        Group {
            switch phase {
            case .working:
                Spinner(color: Theme.color(for: phase), lineWidth: size / 6)
            case .waiting:
                Image(systemName: "exclamationmark.circle.fill")
                    .resizable()
                    .foregroundStyle(Theme.color(for: phase))
                    .symbolEffect(.pulse, options: .repeating)
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .foregroundStyle(Theme.color(for: phase))
                    .symbolEffect(.bounce.down, options: .nonRepeating, value: changedAt)
            case .idle:
                Circle().fill(Theme.color(for: phase)).padding(size * 0.25)
            }
        }
        .frame(width: size, height: size)
    }
}

struct Spinner: View {
    let color: Color
    let lineWidth: CGFloat
    @State private var isRotating = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(
                AngularGradient(colors: [color.opacity(0.35), color], center: .center, startAngle: .zero, endAngle: .degrees(252)),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
            )
            .rotationEffect(.degrees(isRotating ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: isRotating)
            .onAppear { isRotating = true }
    }
}

/// A usage ring: muted track, clay → orange arc for the used share.
struct UsageRing: View {
    let percent: Double?
    var diameter: CGFloat = 12
    var lineWidth: CGFloat = 2

    var body: some View {
        let used = percent ?? 0
        ZStack {
            Circle().stroke(Theme.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: Self.fraction(used))
                .stroke(
                    AngularGradient(colors: Theme.usageGradient(used), center: .center,
                                    startAngle: .zero, endAngle: .degrees(360 * Self.fraction(used))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: diameter, height: diameter)
        .animation(Metrics.tween, value: used)
    }

    static func fraction(_ percent: Double) -> CGFloat { CGFloat(min(max(percent / 100, 0), 1)) }
}

/// Ring plus its label, e.g. "◔ 5h 34%", for the wide top row.
struct UsageGauge: View {
    let label: String
    let window: UsageWindow?

    var body: some View {
        HStack(spacing: 4) {
            UsageRing(percent: window?.usedPercentage)
            Text(label).foregroundStyle(Theme.tertiaryText)
            Text(UsageText.percent(window))
                .foregroundStyle(window == nil ? Theme.tertiaryText : Theme.secondaryText)
                .contentTransition(.numericText())
        }
        .font(Theme.numberFont)
    }
}

/// Concentric rings for the compact island: outer = 5-hour window, inner = weekly.
struct UsageDualRing: View {
    let usage: UsageSnapshot?
    var size: CGFloat = 13

    var body: some View {
        ZStack {
            UsageRing(percent: usage?.fiveHour?.usedPercentage, diameter: size, lineWidth: 1.8)
            UsageRing(percent: usage?.sevenDay?.usedPercentage, diameter: size - 6, lineWidth: 1.8)
        }
        .frame(width: size, height: size)
    }
}

/// The expanded view's centrepiece: label, large figure, gradient meter, reset countdown.
struct UsageMeter: View {
    let title: String
    let window: UsageWindow?
    let now: Date
    var forecast: ForecastText.Line?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Text(UsageText.percent(window))
                    .font(Theme.figureFont)
                    .foregroundStyle(window == nil ? Theme.tertiaryText : Theme.primaryText)
                    .contentTransition(.numericText())
            }
            meter
            VStack(alignment: .leading, spacing: 4) {
                Text(UsageText.reset(window, now: now) ?? "No data yet")
                    .foregroundStyle(Theme.tertiaryText)
                if let forecast {
                    Text(forecast.text).foregroundStyle(forecast.isWarning ? Theme.danger : Theme.tertiaryText)
                }
            }
            .font(Theme.metaFont)
            .monospacedDigit()
            .lineLimit(1)
        }
        .animation(Metrics.tween, value: window?.usedPercentage)
    }

    private var meter: some View {
        let used = window?.usedPercentage ?? 0
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule()
                    .fill(LinearGradient(colors: Theme.usageGradient(used), startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(proxy.size.width * UsageRing.fraction(used), used > 0 ? Metrics.meterHeight : 0))
            }
        }
        .frame(height: Metrics.meterHeight)
    }
}

/// One wording for the two usage windows everywhere in the island.
enum UsageText {
    static let fiveHour = "5h"
    static let week = "Week"

    static func percent(_ window: UsageWindow?) -> String {
        window.map { "\(Int($0.usedPercentage.rounded()))%" } ?? "–"
    }

    static func reset(_ window: UsageWindow?, now: Date) -> String? {
        guard let resetsAt = window?.resetsAt else { return nil }
        return "Resets in \(DurationFormatter.short(resetsAt.timeIntervalSince(now)))"
    }
}
