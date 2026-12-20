import ClaudicatorCore
import Foundation

/// Wording for usage projections, shared by the hover peek and the expanded meters.
enum ForecastText {
    struct Line {
        let text: String
        /// True when the limit will be (or already is) hit before the reset.
        let isWarning: Bool
    }

    static func forecast(_ window: UsageWindow?, length: TimeInterval, baseline: UsageSample?, now: Date) -> UsageForecastResult? {
        window.map { UsageForecast.project($0, length: length, baseline: baseline, now: now) }
    }

    /// 5h uses the focus pace when one runs; the week always uses its window average, since a
    /// short burst extrapolated over days assumes nobody sleeps.
    static func pair(_ usage: UsageSnapshot?, focus: FocusSession?, now: Date) -> (fiveHour: UsageForecastResult?, week: UsageForecastResult?) {
        (forecast(usage?.fiveHour, length: UsageForecast.fiveHourLength, baseline: focus?.fiveHourBaseline, now: now),
         forecast(usage?.sevenDay, length: UsageForecast.weekLength, baseline: nil, now: now))
    }

    /// "5h limit at 15:42 · in 1h 12m", "Week ≈ 48% at reset", "5h limit reached".
    /// Without a label (under a meter that already names the window): "Limit at 15:42 · in 1h 12m".
    static func line(label: String?, window: UsageWindow?, result: UsageForecastResult?, now: Date) -> Line? {
        guard let window, let result else { return nil }
        let prefix = label.map { "\($0) " } ?? ""
        let text: String
        var isWarning = true
        switch result.projection {
        case .hitsLimit(let at):
            text = "\(prefix)limit at \(clock(at, now: now)) · in \(DurationFormatter.short(at.timeIntervalSince(now)))"
        case .atLimit:
            text = "\(prefix)limit reached"
        case .staysUnder(let percent):
            text = "\(prefix)≈ \(Int(percent.rounded()))% at reset"
            isWarning = false
        case .unknown:
            guard let reset = UsageText.reset(window, now: now) else { return nil }
            text = label.map { "\($0) · \(reset.lowercased())" } ?? reset
            isWarning = false
        }
        return Line(text: text.prefix(1).uppercased() + text.dropFirst(), isWarning: isWarning)
    }

    static func basisLabel(_ results: [UsageForecastResult?]) -> String? {
        let bases = results.compactMap { $0 }.filter { $0.projection != .unknown }.map(\.basis)
        guard !bases.isEmpty else { return nil }
        return bases.contains(.focus) ? "at focus pace" : "at window pace"
    }

    /// "15:42" today, "Tue 15:42" further out.
    private static func clock(_ date: Date, now: Date) -> String {
        let sameDay = Calendar.current.isDate(date, inSameDayAs: now)
        return date.formatted(sameDay ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).hour().minute())
    }
}
