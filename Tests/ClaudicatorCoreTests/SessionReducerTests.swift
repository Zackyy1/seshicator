import Foundation
import Testing
@testable import ClaudicatorCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func event(_ kind: HookEvent.Kind, _ id: String = "s1", at offset: TimeInterval = 0,
                   tool: String? = nil, activity: String? = nil, prompt: String? = nil,
                   message: String? = nil, type: String? = nil) -> HookEvent {
    HookEvent(kind: kind, sessionId: id, cwd: "/p/\(id)", tool: tool, activity: activity,
              prompt: prompt, message: message, notificationType: type, at: t0.addingTimeInterval(offset))
}

private func entry(_ id: String, status: String? = "idle", statusAt offset: TimeInterval = 0) -> RegistryEntry {
    RegistryEntry(pid: 100, sessionId: id, cwd: "/p/\(id)", name: "Session \(id)", status: status,
                  kind: "interactive", startedAt: t0, statusUpdatedAt: t0.addingTimeInterval(offset))
}

@Suite struct SessionReducerTests {
    @Test func promptThenToolMakesSessionWorkingWithActivity() throws {
        var state = SessionReducer.apply(event(.userPromptSubmit, prompt: "fix it"), to: .empty)
        state = SessionReducer.apply(event(.preToolUse, at: 1, tool: "Read", activity: "Reading a.swift"), to: state)
        let session = try #require(state.sessions["s1"])
        #expect(session.phase == .working)
        #expect(session.activity == "Reading a.swift")
        #expect(session.lastPrompt == "fix it")
        #expect(session.history.map(\.text) == ["Reading a.swift"])
        #expect(session.hasHookData)
    }

    @Test func applyDoesNotMutateInputState() {
        let before = SessionReducer.apply(event(.userPromptSubmit), to: .empty)
        _ = SessionReducer.apply(event(.stop, at: 1), to: before)
        #expect(before.sessions["s1"]?.phase == .working)
    }

    @Test func stopMarksDoneAndRecordsTransitionTime() throws {
        var state = SessionReducer.apply(event(.userPromptSubmit), to: .empty)
        state = SessionReducer.apply(event(.stop, at: 30), to: state)
        let session = try #require(state.sessions["s1"])
        #expect(session.phase == .done)
        #expect(session.phaseChangedAt == t0.addingTimeInterval(30))
    }

    @Test func permissionNotificationWaitsButIdlePromptDoesNot() {
        let working = SessionReducer.apply(event(.userPromptSubmit), to: .empty)
        let waiting = SessionReducer.apply(event(.notification, at: 1, message: "Needs permission", type: "permission_prompt"), to: working)
        #expect(waiting.sessions["s1"]?.phase == .waiting)
        #expect(waiting.sessions["s1"]?.activity == "Needs permission")

        let done = SessionReducer.apply(event(.stop, at: 2), to: working)
        let idleNudge = SessionReducer.apply(event(.notification, at: 60, message: "Claude is waiting for your input", type: "idle_prompt"), to: done)
        #expect(idleNudge.sessions["s1"]?.phase == .done)
    }

    @Test func postToolUseResumesWorkingAfterPermission() {
        var state = SessionReducer.apply(event(.notification, message: "perm", type: "permission_prompt"), to: .empty)
        state = SessionReducer.apply(event(.postToolUse, at: 1, tool: "Bash"), to: state)
        #expect(state.sessions["s1"]?.phase == .working)
    }

    @Test func historyIsCapped() {
        var state = SessionsState.empty
        for i in 0..<20 {
            state = SessionReducer.apply(event(.preToolUse, at: Double(i), tool: "Read", activity: "step \(i)"), to: state)
        }
        let history = state.sessions["s1"]?.history ?? []
        #expect(history.count == SessionReducer.historyLimit)
        #expect(history.last?.text == "step 19")
    }

    @Test func sessionEndRemovesSession() {
        let state = SessionReducer.apply(event(.sessionEnd, at: 1), to: SessionReducer.apply(event(.sessionStart), to: .empty))
        #expect(state.sessions["s1"] == nil)
    }

    @Test func registryCreatesLiveSessionsAndDropsStaleOnes() {
        var state = SessionReducer.apply(event(.sessionStart, "gone"), to: .empty)
        state = SessionReducer.merge(registry: [entry("s1", status: "busy")], into: state, now: t0.addingTimeInterval(60))
        #expect(state.sessions["s1"]?.isLive == true)
        #expect(state.sessions["s1"]?.phase == .working)
        #expect(state.sessions["s1"]?.name == "Session s1")
        #expect(state.sessions["gone"] == nil)
    }

    @Test func registryKeepsVeryRecentHookOnlySessions() {
        let state = SessionReducer.merge(registry: [], into: SessionReducer.apply(event(.sessionStart), to: .empty), now: t0.addingTimeInterval(1))
        #expect(state.sessions["s1"] != nil)
        #expect(state.sessions["s1"]?.isLive == false)
    }

    @Test func newerRegistryIdleOverridesWorkingAfterInterrupt() {
        let working = SessionReducer.apply(event(.preToolUse, tool: "Bash", activity: "x"), to: .empty)
        let interrupted = SessionReducer.merge(registry: [entry("s1", status: "idle", statusAt: 10)], into: working, now: t0.addingTimeInterval(11))
        #expect(interrupted.sessions["s1"]?.phase == .idle)

        let stale = SessionReducer.merge(registry: [entry("s1", status: "idle", statusAt: -10)], into: working, now: t0.addingTimeInterval(11))
        #expect(stale.sessions["s1"]?.phase == .working)
    }

    @Test func registryNeverClearsWaitingOrDone() {
        let waiting = SessionReducer.apply(event(.notification, message: "perm", type: "permission_prompt"), to: .empty)
        let merged = SessionReducer.merge(registry: [entry("s1", status: "idle", statusAt: 10)], into: waiting, now: t0.addingTimeInterval(11))
        #expect(merged.sessions["s1"]?.phase == .waiting)
    }

    @Test func primaryPrefersWaitingThenWorkingThenMostRecent() {
        var state = SessionsState.empty
        state = SessionReducer.apply(event(.stop, "a", at: 5), to: state)
        state = SessionReducer.apply(event(.preToolUse, "b", at: 1, tool: "Read", activity: "x"), to: state)
        state = SessionReducer.merge(registry: [entry("a"), entry("b")], into: state, now: t0.addingTimeInterval(6))
        #expect(SessionReducer.primary(state)?.id == "b")

        state = SessionReducer.apply(event(.notification, "a", at: 7, message: "perm", type: "permission_prompt"), to: state)
        #expect(SessionReducer.primary(state)?.id == "a")
        #expect(SessionReducer.visibleSessions(state).count == 2)
    }

    @Test func usageKeepsNewestSnapshot() {
        let newer = UsageSnapshot(fiveHour: UsageWindow(usedPercentage: 50, resetsAt: nil), sevenDay: nil, updatedAt: t0.addingTimeInterval(10))
        let older = UsageSnapshot(fiveHour: UsageWindow(usedPercentage: 10, resetsAt: nil), sevenDay: nil, updatedAt: t0)
        let state = SessionReducer.apply(usage: older, to: SessionReducer.apply(usage: newer, to: .empty))
        #expect(state.usage?.fiveHour?.usedPercentage == 50)
    }
}

private func agentEvent(_ kind: HookEvent.Kind, _ agent: String?, at offset: TimeInterval = 0) -> HookEvent {
    HookEvent(kind: kind, sessionId: "s1", cwd: "/p/s1", agentId: agent, at: t0.addingTimeInterval(offset))
}

@Suite struct SubagentAndQuestionTests {
    @Test func subagentsAreCountedUntilTheyStop() {
        var state = SessionReducer.apply(event(.userPromptSubmit), to: .empty)
        state = SessionReducer.apply(agentEvent(.subagentStart, "a1", at: 1), to: state)
        state = SessionReducer.apply(agentEvent(.subagentStart, "a2", at: 2), to: state)
        #expect(state.sessions["s1"]?.subagentCount == 2)
        state = SessionReducer.apply(agentEvent(.subagentStop, "a1", at: 3), to: state)
        #expect(state.sessions["s1"]?.subagentCount == 1)
        #expect(state.sessions["s1"]?.phase == .working)
    }

    @Test func subagentStopWithoutIdStillDecrements() {
        var state = SessionReducer.apply(agentEvent(.subagentStart, nil), to: .empty)
        state = SessionReducer.apply(agentEvent(.subagentStop, nil, at: 1), to: state)
        #expect(state.sessions["s1"]?.subagentCount == 0)
        state = SessionReducer.apply(agentEvent(.subagentStop, nil, at: 2), to: state)
        #expect(state.sessions["s1"]?.subagentCount == 0)
    }

    @Test func backgroundSubagentsKeepSessionBusyAfterMainTurnEnds() throws {
        var state = SessionReducer.apply(agentEvent(.subagentStart, "a1"), to: .empty)
        state = SessionReducer.apply(event(.stop, at: 5), to: state)
        let session = try #require(state.sessions["s1"])
        #expect(session.phase == .done)
        #expect(session.isBusy)
    }

    @Test func sessionStartClearsSubagents() {
        var state = SessionReducer.apply(agentEvent(.subagentStart, "a1"), to: .empty)
        state = SessionReducer.apply(event(.sessionStart, at: 1), to: state)
        #expect(state.sessions["s1"]?.subagentCount == 0)
    }

    @Test func newerRegistryIdleClearsSubagentsMissedByInterrupt() {
        var state = SessionReducer.apply(agentEvent(.subagentStart, "a1"), to: .empty)
        state = SessionReducer.merge(registry: [entry("s1", status: "idle", statusAt: 10)], into: state, now: t0.addingTimeInterval(11))
        #expect(state.sessions["s1"]?.subagentCount == 0)

        var fresh = SessionReducer.apply(agentEvent(.subagentStart, "a1", at: 20), to: .empty)
        fresh = SessionReducer.merge(registry: [entry("s1", status: "idle", statusAt: 10)], into: fresh, now: t0.addingTimeInterval(21))
        #expect(fresh.sessions["s1"]?.subagentCount == 1)
    }

    @Test func askUserQuestionWaitsOnTheUserThenResumes() {
        var state = SessionReducer.apply(event(.userPromptSubmit), to: .empty)
        state = SessionReducer.apply(event(.preToolUse, at: 1, tool: "AskUserQuestion", activity: "Asks: Which?"), to: state)
        #expect(state.sessions["s1"]?.phase == .waiting)
        #expect(state.sessions["s1"]?.activity == "Asks: Which?")
        state = SessionReducer.apply(event(.postToolUse, at: 60, tool: "AskUserQuestion"), to: state)
        #expect(state.sessions["s1"]?.phase == .working)
    }
}
