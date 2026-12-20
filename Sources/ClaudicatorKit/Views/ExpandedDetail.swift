import AppKit
import ClaudicatorCore
import SwiftUI

/// Click-to-expand panel: every live session with recent steps, then the usage meters.
/// Sized to its content; the island measures it so there is no empty band.
struct ExpandedDetail: View {
    static let maxCards = 3

    let sessions: [SessionSnapshot]
    let usage: UsageSnapshot?
    let focus: FocusStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    FocusCard(focus: focus, now: context.date)
                    ForEach(sessions.prefix(Self.maxCards)) { SessionCard(session: $0, now: context.date) }
                    if sessions.count > Self.maxCards {
                        Text("+\(sessions.count - Self.maxCards) more sessions")
                            .font(Theme.metaFont)
                            .foregroundStyle(Theme.tertiaryText)
                            .frame(height: Metrics.rowHeight)
                    }
                }
                footer(now: context.date)
            }
        }
        .padding(.horizontal, Layout.contentInset + Layout.earRadius)
        .padding(.top, 8)
        .padding(.bottom, 20)
    }

    private func footer(now: Date) -> some View {
        let (fiveHour, week) = ForecastText.pair(usage, focus: focus.current, now: now)
        return HStack(alignment: .top, spacing: 24) {
            UsageMeter(title: "5h limit", window: usage?.fiveHour, now: now, forecast: forecastLine(usage?.fiveHour, fiveHour, now: now))
            UsageMeter(title: "Week limit", window: usage?.sevenDay, now: now, forecast: forecastLine(usage?.sevenDay, week, now: now))
            QuitButton()
        }
        .padding(.horizontal, 4)
    }

    /// The meter already shows the reset countdown, so an unknown projection adds nothing.
    private func forecastLine(_ window: UsageWindow?, _ result: UsageForecastResult?, now: Date) -> ForecastText.Line? {
        guard result?.projection != .unknown else { return nil }
        return ForecastText.line(label: nil, window: window, result: result, now: now)
    }
}

private struct QuitButton: View {
    @State private var isHovered = false

    var body: some View {
        Button {
            NSApp.terminate(nil)
        } label: {
            Image(systemName: "power")
                .font(.system(size: 12))
                .foregroundStyle(isHovered ? Theme.primaryText : Theme.tertiaryText)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isHovered ? Theme.track : .clear))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(Metrics.fade, value: isHovered)
        .help("Quit Claudicator")
    }
}
