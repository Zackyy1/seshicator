import Foundation
import Testing
@testable import ClaudicatorCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let interval: TimeInterval = 60

private func session(_ id: String, _ phase: Phase, subagents: [String] = []) -> SessionSnapshot {
    SessionSnapshot(id: id, cwd: "/p/\(id)", phase: phase, updatedAt: t0, activeSubagents: subagents, isLive: true)
}

/// Ticks once per second from `from` to `to` (inclusive) with fixed sessions; returns the nudge count.
private func run(_ focus: inout FocusSession, _ sessions: [SessionSnapshot], from: Int, to: Int) -> Int {
    var nudges = 0
    for second in from...to {
        let result = FocusEngine.tick(focus, sessions: sessions, now: t0.addingTimeInterval(Double(second)), nudgeInterval: interval)
        focus = result.focus
        if result.shouldNudge { nudges += 1 }
    }
    return nudges
}

@Suite struct FocusEngineTests {
    @Test func needsYouWhenAnySessionFinishedOrAsks() {
        #expect(FocusEngine.needsYou([session("a", .working), session("b", .done)]))
        #expect(FocusEngine.needsYou([session("a", .working), session("b", .waiting)]))
    }

    @Test func strayIdleSessionNextToWorkingOneDoesNotNag() {
        #expect(!FocusEngine.needsYou([session("a", .working), session("b", .idle)]))
    }

    @Test func needsYouWhenNothingIsBusy() {
        #expect(FocusEngine.needsYou([]))
        #expect(FocusEngine.needsYou([session("a", .idle)]))
    }

    @Test func finishedSessionWithRunningSubagentsCountsAsBusy() {
        #expect(!FocusEngine.needsYou([session("a", .done, subagents: ["x"])]))
    }

    @Test func nudgesEveryIntervalWhileClaudeWaits() {
        var focus = FocusEngine.start(at: t0, usage: nil)
        let nudges = run(&focus, [session("a", .done)], from: 1, to: 181)
        #expect(nudges == 3)
        #expect(focus.nudgeCount == 3)
    }

    @Test func noNudgesWhileClaudeWorks() {
        var focus = FocusEngine.start(at: t0, usage: nil)
        #expect(run(&focus, [session("a", .working)], from: 1, to: 300) == 0)
    }

    @Test func handoffTimeIsRecordedWhenClaudeResumes() {
        var focus = FocusEngine.start(at: t0, usage: nil)
        _ = run(&focus, [session("a", .working)], from: 1, to: 10)
        _ = run(&focus, [session("a", .done)], from: 11, to: 41)
        _ = run(&focus, [session("a", .working)], from: 42, to: 50)
        #expect(focus.handoffCount == 1)
        #expect(focus.averageHandoff == 31)
    }

    @Test func countsFinishedTurnsAndBusyShare() {
        var focus = FocusEngine.start(at: t0, usage: nil)
        _ = run(&focus, [session("a", .working)], from: 1, to: 30)
        _ = run(&focus, [session("a", .done)], from: 31, to: 40)
        #expect(focus.turnsCompleted == 1)
        #expect(focus.busySeconds == 30)
        #expect(focus.idleSeconds == 10)
        #expect(focus.busyShare == 0.75)
    }

    @Test func sleepGapsAreNotCounted() {
        var focus = FocusEngine.start(at: t0, usage: nil)
        focus = FocusEngine.tick(focus, sessions: [session("a", .working)], now: t0.addingTimeInterval(1), nudgeInterval: interval).focus
        focus = FocusEngine.tick(focus, sessions: [session("a", .working)], now: t0.addingTimeInterval(3_600), nudgeInterval: interval).focus
        #expect(focus.busySeconds <= 1 + FocusEngine.maxTickGap)
    }

    @Test func startCapturesFiveHourBaseline() {
        let usage = UsageSnapshot(fiveHour: UsageWindow(usedPercentage: 12, resetsAt: nil),
                                  sevenDay: UsageWindow(usedPercentage: 40, resetsAt: nil), updatedAt: t0)
        let focus = FocusEngine.start(at: t0, usage: usage)
        #expect(focus.fiveHourBaseline == UsageSample(percent: 12, at: t0))
    }
}
