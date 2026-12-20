import ClaudicatorCore
import SwiftUI

/// One session in the expanded panel: who, what it's doing, your last prompt, and a
/// transcript rail of its recent steps.
struct SessionCard: View {
    static let visibleHistory = 3

    let session: SessionSnapshot
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            VStack(alignment: .leading, spacing: 4) {
                Text(session.phase == .done ? "Finished" : (session.activity ?? CollapsedRow.headline(for: session)))
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .frame(height: Metrics.rowHeight)
                if let prompt = session.lastPrompt {
                    HStack(spacing: 8) {
                        Text("›").foregroundStyle(Theme.claude)
                        Text(prompt).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                    .font(Theme.numberFont)
                    .frame(height: Metrics.rowHeight)
                }
            }
            if !session.history.isEmpty { HistoryRail(entries: recentHistory, isLive: session.phase == .working, now: now) }
        }
        .padding(Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
    }

    private var header: some View {
        HStack(spacing: 8) {
            StatusIndicator(phase: session.phase, changedAt: session.phaseChangedAt)
            Text(session.title)
                .font(Theme.titleFont)
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
            Text(abbreviatedPath)
                .font(Theme.metaFont)
                .foregroundStyle(Theme.tertiaryText)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 8)
            if session.subagentCount > 0 {
                Label("\(session.subagentCount)", systemImage: "person.2")
                    .font(Theme.numberFont)
                    .foregroundStyle(Theme.secondaryText)
                    .help("Subagents running")
            }
            Text("\(Theme.label(for: session.phase)) \(DurationFormatter.short(now.timeIntervalSince(session.phaseChangedAt)))")
                .font(Theme.numberFont)
                .foregroundStyle(Theme.tertiaryText)
        }
        .frame(height: Metrics.rowHeight)
    }

    private var recentHistory: [ActivityEntry] {
        Array(session.history.suffix(Self.visibleHistory).reversed())
    }

    private var abbreviatedPath: String {
        (session.cwd as NSString).abbreviatingWithTildeInPath
    }
}

/// Recent tool steps on a thin vertical rail, newest on top. While the session works,
/// the newest step's icon is lit in Claude orange.
private struct HistoryRail: View {
    static let iconColumn: CGFloat = 12
    static let rowHeight: CGFloat = 20

    let entries: [ActivityEntry]
    let isLive: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                row(entry, index: index)
            }
        }
    }

    private func row(_ entry: ActivityEntry, index: Int) -> some View {
        let isCurrent = isLive && index == 0
        return HStack(spacing: 8) {
            ZStack {
                rail(index: index)
                Image(systemName: Theme.icon(forTool: entry.tool))
                    .font(.system(size: 9))
                    .foregroundStyle(isCurrent ? Theme.claude : Theme.tertiaryText)
                    .frame(width: Self.iconColumn, height: Self.iconColumn)
                    .background(Theme.cardTop)
            }
            .frame(width: Self.iconColumn, height: Self.rowHeight)
            Text(entry.text)
                .foregroundStyle(isCurrent ? Theme.secondaryText : Theme.tertiaryText)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(DurationFormatter.short(now.timeIntervalSince(entry.at)) + " ago")
                .font(Theme.numberFont)
                .foregroundStyle(Theme.tertiaryText)
        }
        .font(Theme.metaFont)
        .frame(height: Self.rowHeight)
    }

    /// Line segment through the icon column: no stub above the first row or below the last.
    private func rail(index: Int) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(index == 0 ? .clear : Theme.rail)
            Rectangle().fill(index == entries.count - 1 ? .clear : Theme.rail)
        }
        .frame(width: 1)
    }
}
