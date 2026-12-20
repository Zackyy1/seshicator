import ClaudicatorCore
import SwiftUI

/// The peek shown on hover: full activity line, which session, how long, where usage is
/// heading, and the focus controls.
struct HoverDetail: View {
    let primary: SessionSnapshot?
    let otherCount: Int
    var subagentCount = 0
    let usage: UsageSnapshot?
    let focus: FocusStore
    var showInfo: () -> Void = {}

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 4) {
                if let primary {
                    sessionRows(primary, now: context.date)
                } else {
                    Text("No Claude session open")
                        .font(Theme.titleFont)
                        .foregroundStyle(Theme.primaryText)
                        .padding(.bottom, 4)
                }
                forecastRow(now: context.date)
                FocusBar(focus: focus, now: context.date, showInfo: showInfo)
                    .padding(.top, 8)
            }
        }
        .padding(.horizontal, Layout.contentInset + Layout.earRadius)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func sessionRows(_ primary: SessionSnapshot, now: Date) -> some View {
        Text(primary.phase == .waiting ? (primary.activity ?? "Needs your input") : CollapsedRow.headline(for: primary))
            .font(Theme.titleFont)
            .foregroundStyle(Theme.primaryText)
            .lineLimit(2)
            .padding(.bottom, 4)

        HStack(spacing: 8) {
            Text(primary.title).lineLimit(1)
            Text(primary.projectName).lineLimit(1).foregroundStyle(Theme.tertiaryText)
            Spacer(minLength: 8)
            Text("\(Theme.label(for: primary.phase)) \(DurationFormatter.short(now.timeIntervalSince(primary.phaseChangedAt)))")
                .font(Theme.numberFont)
                .foregroundStyle(Theme.tertiaryText)
        }
        .font(Theme.bodyFont)
        .foregroundStyle(Theme.secondaryText)
        .frame(height: Metrics.rowHeight)

        let details = detailParts(primary, now: now)
        if !details.isEmpty || otherCount > 0 {
            HStack(spacing: 8) {
                Text(details.joined(separator: " · ")).monospacedDigit()
                Spacer(minLength: 8)
                if otherCount > 0 { Text("+\(otherCount) more · click to expand") }
            }
            .font(Theme.metaFont)
            .foregroundStyle(Theme.tertiaryText)
            .frame(height: Metrics.rowHeight)
        }
    }

    /// "3 subagents running · step 2m 10s": how long the current tool has been going lets you
    /// tell a long build from a hang without a heuristic guessing for you.
    private func detailParts(_ primary: SessionSnapshot, now: Date) -> [String] {
        var parts: [String] = []
        if subagentCount > 0 { parts.append("\(subagentCount) subagent\(subagentCount == 1 ? "" : "s") running") }
        if primary.phase == .working, let step = primary.history.last {
            parts.append("step \(DurationFormatter.short(now.timeIntervalSince(step.at)))")
        }
        return parts
    }

    private func forecastRow(now: Date) -> some View {
        let (fiveHour, week) = ForecastText.pair(usage, focus: focus.current, now: now)
        let lines = [
            ForecastText.line(label: UsageText.fiveHour, window: usage?.fiveHour, result: fiveHour, now: now),
            ForecastText.line(label: UsageText.week, window: usage?.sevenDay, result: week, now: now),
        ].compactMap { $0 }
        return HStack(spacing: 8) {
            if lines.isEmpty {
                Text("Usage appears after Claude's status line updates")
            } else {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if index > 0 { Text("·") }
                    Text(line.text).foregroundStyle(line.isWarning ? Theme.danger : Theme.tertiaryText)
                }
            }
            Spacer(minLength: 8)
            if let basis = ForecastText.basisLabel([fiveHour]) { Text(basis) }
        }
        .font(Theme.metaFont)
        .foregroundStyle(Theme.tertiaryText)
        .monospacedDigit()
        .lineLimit(1)
        .frame(height: Metrics.rowHeight)
    }
}
