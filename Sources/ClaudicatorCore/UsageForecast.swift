import Foundation

/// A usage percentage observed at a moment, e.g. when a focus started.
public struct UsageSample: Equatable, Sendable {
    public let percent: Double
    public let at: Date

    public init(percent: Double, at: Date) {
        self.percent = percent
        self.at = at
    }
}

public enum UsageProjection: Equatable, Sendable {
    /// At the current pace the limit is reached before the window resets.
    case hitsLimit(at: Date)
    /// The window resets first; this is roughly where usage will be by then.
    case staysUnder(percentAtReset: Double)
    case atLimit
    /// Not enough signal yet (no reset time, or the window only just opened).
    case unknown
}

public struct UsageForecastResult: Equatable, Sendable {
    public enum Basis: Equatable, Sendable {
        /// Pace measured since the current focus started.
        case focus
        /// Average pace since the usage window opened.
        case window
    }

    public let projection: UsageProjection
    public let basis: Basis
}

/// Straight-line projection of a usage window: "at the pace so far, when do I hit 100%?"
public enum UsageForecast {
    public static let fiveHourLength: TimeInterval = 5 * 3_600
    public static let weekLength: TimeInterval = 7 * 86_400
    /// Below this much observed time a rate is mostly noise.
    static let minimumSpan: TimeInterval = 5 * 60
    static let limit = 100.0

    /// Uses the focus baseline when it lies inside the current window and is old enough;
    /// otherwise the window's average pace (usage counted from zero at window start).
    public static func project(_ window: UsageWindow, length: TimeInterval, baseline: UsageSample?, now: Date) -> UsageForecastResult {
        guard let resetsAt = window.resetsAt else { return UsageForecastResult(projection: .unknown, basis: .window) }
        let used = window.usedPercentage
        let windowStart = resetsAt.addingTimeInterval(-length)

        if let baseline, baseline.at >= windowStart, now.timeIntervalSince(baseline.at) >= minimumSpan {
            let rate = max(used - baseline.percent, 0) / now.timeIntervalSince(baseline.at)
            return UsageForecastResult(projection: projection(used: used, rate: rate, resetsAt: resetsAt, now: now), basis: .focus)
        }
        let elapsed = now.timeIntervalSince(windowStart)
        guard elapsed >= minimumSpan || used >= limit else { return UsageForecastResult(projection: .unknown, basis: .window) }
        let rate = used / max(elapsed, 1)
        return UsageForecastResult(projection: projection(used: used, rate: rate, resetsAt: resetsAt, now: now), basis: .window)
    }

    private static func projection(used: Double, rate: Double, resetsAt: Date, now: Date) -> UsageProjection {
        guard used < limit else { return .atLimit }
        let untilReset = max(resetsAt.timeIntervalSince(now), 0)
        guard rate > 0 else { return .staysUnder(percentAtReset: used) }
        let untilLimit = (limit - used) / rate
        if untilLimit < untilReset { return .hitsLimit(at: now.addingTimeInterval(untilLimit)) }
        return .staysUnder(percentAtReset: used + rate * untilReset)
    }
}
