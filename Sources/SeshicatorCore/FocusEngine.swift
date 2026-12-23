import Foundation

/// A stretch of time where keeping Claude busy is the user's main job. Tracks how much of it
/// Claude spent working versus waiting on the user, and when to nudge the user back.
public struct FocusSession: Equatable, Sendable {
    public let startedAt: Date
    /// 5-hour usage when the focus started; the forecast measures the focus's own pace from it.
    public let fiveHourBaseline: UsageSample?
    public internal(set) var endedAt: Date?

    public internal(set) var busySeconds: TimeInterval = 0
    public internal(set) var idleSeconds: TimeInterval = 0
    public internal(set) var turnsCompleted = 0
    public internal(set) var nudgeCount = 0
    /// Times Claude went from needing the user back to working, and the total wait across them.
    public internal(set) var handoffCount = 0
    public internal(set) var totalHandoffSeconds: TimeInterval = 0
    /// Since when Claude has been waiting on the user (nil while Claude is busy).
    public internal(set) var needsYouSince: Date?

    var lastNudgeAt: Date?
    var lastTickAt: Date
    var lastPhases: [String: Phase] = [:]

    public var busyShare: Double? {
        let total = busySeconds + idleSeconds
        return total > 0 ? busySeconds / total : nil
    }

    public var averageHandoff: TimeInterval? {
        handoffCount > 0 ? totalHandoffSeconds / Double(handoffCount) : nil
    }

    public func duration(now: Date) -> TimeInterval {
        (endedAt ?? now).timeIntervalSince(startedAt)
    }
}

public enum FocusEngine {
    /// Longer gaps between ticks (sleep, a stalled main thread) are not counted as time.
    public static let maxTickGap: TimeInterval = 5

    public static func start(at now: Date, usage: UsageSnapshot?) -> FocusSession {
        let baseline = usage?.fiveHour.map { UsageSample(percent: $0.usedPercentage, at: now) }
        return FocusSession(startedAt: now, fiveHourBaseline: baseline, lastTickAt: now)
    }

    public static func end(_ focus: FocusSession, at now: Date) -> FocusSession {
        var next = focus
        next.endedAt = now
        return next
    }

    /// Claude is waiting on the user: a session finished or asked something, or nothing is busy.
    /// An idle session next to a busy one is ignored, so a parked terminal does not nag.
    public static func needsYou(_ sessions: [SessionSnapshot]) -> Bool {
        let handedBack = sessions.contains { !$0.isBusy && ($0.phase == .done || $0.phase == .waiting) }
        return handedBack || !sessions.contains(where: \.isBusy)
    }

    /// Advances the focus to `now`. `shouldNudge` is true when the user should be reminded.
    public static func tick(_ focus: FocusSession, sessions: [SessionSnapshot], now: Date,
                            nudgeInterval: TimeInterval) -> (focus: FocusSession, shouldNudge: Bool) {
        var next = focus
        let elapsed = min(max(now.timeIntervalSince(focus.lastTickAt), 0), maxTickGap)
        if sessions.contains(where: \.isBusy) { next.busySeconds += elapsed } else { next.idleSeconds += elapsed }
        next.turnsCompleted += sessions.filter { focus.lastPhases[$0.id] == .working && $0.phase == .done }.count
        next.lastPhases = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.phase) })
        next.lastTickAt = now

        guard needsYou(sessions) else {
            if let since = focus.needsYouSince {
                next.handoffCount += 1
                next.totalHandoffSeconds += now.timeIntervalSince(since)
            }
            next.needsYouSince = nil
            next.lastNudgeAt = nil
            return (next, false)
        }
        // The phase-change flash is the first signal; reminders follow every interval after it.
        let lastSignal = focus.lastNudgeAt ?? focus.needsYouSince ?? now
        if next.needsYouSince == nil { next.needsYouSince = now }
        guard now.timeIntervalSince(lastSignal) >= nudgeInterval else {
            next.lastNudgeAt = lastSignal
            return (next, false)
        }
        next.lastNudgeAt = now
        next.nudgeCount += 1
        return (next, true)
    }
}
