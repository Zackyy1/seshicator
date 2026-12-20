import Foundation
import Testing
@testable import ClaudicatorCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let hour: TimeInterval = 3_600
private let fiveHours = UsageForecast.fiveHourLength

@Suite struct UsageForecastTests {
    @Test func windowAveragePaceProjectsWhenLimitIsHit() throws {
        // Window opened 2h ago (resets in 3h); 50% used → 25%/h → the other 50% takes 2h, before the reset.
        let window = UsageWindow(usedPercentage: 50, resetsAt: now.addingTimeInterval(3 * hour))
        let forecast = UsageForecast.project(window, length: fiveHours, baseline: nil, now: now)
        #expect(forecast.basis == .window)
        #expect(forecast.projection == .hitsLimit(at: now.addingTimeInterval(2 * hour)))
    }

    @Test func slowPaceStaysUnderAndReportsPercentAtReset() {
        // 2h elapsed, 20% used → 10%/h; 3h more → 50% at reset.
        let window = UsageWindow(usedPercentage: 20, resetsAt: now.addingTimeInterval(3 * hour))
        let forecast = UsageForecast.project(window, length: fiveHours, baseline: nil, now: now)
        #expect(forecast.projection == .staysUnder(percentAtReset: 50))
    }

    @Test func focusBaselineInsideWindowDrivesThePace() {
        // Focus started 30 min ago at 40%; now 50% → 20%/h; 50% left → 2.5h, before the 3h reset.
        let window = UsageWindow(usedPercentage: 50, resetsAt: now.addingTimeInterval(3 * hour))
        let baseline = UsageSample(percent: 40, at: now.addingTimeInterval(-0.5 * hour))
        let forecast = UsageForecast.project(window, length: fiveHours, baseline: baseline, now: now)
        #expect(forecast.basis == .focus)
        #expect(forecast.projection == .hitsLimit(at: now.addingTimeInterval(2.5 * hour)))
    }

    @Test func baselineFromBeforeTheWindowFallsBackToWindowPace() {
        let window = UsageWindow(usedPercentage: 20, resetsAt: now.addingTimeInterval(3 * hour))
        let baseline = UsageSample(percent: 90, at: now.addingTimeInterval(-3 * hour))
        let forecast = UsageForecast.project(window, length: fiveHours, baseline: baseline, now: now)
        #expect(forecast.basis == .window)
    }

    @Test func tooFreshBaselineFallsBackToWindowPace() {
        let window = UsageWindow(usedPercentage: 20, resetsAt: now.addingTimeInterval(3 * hour))
        let baseline = UsageSample(percent: 19, at: now.addingTimeInterval(-60))
        #expect(UsageForecast.project(window, length: fiveHours, baseline: baseline, now: now).basis == .window)
    }

    @Test func atOrOverLimitIsReported() {
        let window = UsageWindow(usedPercentage: 100, resetsAt: now.addingTimeInterval(hour))
        #expect(UsageForecast.project(window, length: fiveHours, baseline: nil, now: now).projection == .atLimit)
    }

    @Test func unknownWithoutResetTimeOrWhenWindowJustOpened() {
        let noReset = UsageWindow(usedPercentage: 10, resetsAt: nil)
        #expect(UsageForecast.project(noReset, length: fiveHours, baseline: nil, now: now).projection == .unknown)
        let justOpened = UsageWindow(usedPercentage: 1, resetsAt: now.addingTimeInterval(fiveHours - 30))
        #expect(UsageForecast.project(justOpened, length: fiveHours, baseline: nil, now: now).projection == .unknown)
    }

    @Test func flatPaceStaysAtCurrentPercent() {
        let window = UsageWindow(usedPercentage: 30, resetsAt: now.addingTimeInterval(3 * hour))
        let baseline = UsageSample(percent: 30, at: now.addingTimeInterval(-hour))
        #expect(UsageForecast.project(window, length: fiveHours, baseline: baseline, now: now).projection == .staysUnder(percentAtReset: 30))
    }
}
