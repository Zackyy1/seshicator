import Foundation
import Testing
@testable import ClaudicatorCore

private func data(_ json: String) -> Data { Data(json.utf8) }
private let now = Date(timeIntervalSince1970: 1_800_000_000)

@Suite struct HookEventParserTests {
    @Test func parsesPreToolUseIntoCompactActivity() throws {
        let raw = data(#"{"session_id":"s1","cwd":"/p","hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":"/p/x.swift"}}"#)
        let event = try #require(HookEventParser.parse(raw, now: now))
        #expect(event.kind == .preToolUse)
        #expect(event.sessionId == "s1")
        #expect(event.tool == "Read")
        #expect(event.activity == "Reading x.swift")
        #expect(event.at == now)
    }

    @Test func parsesPromptAndNotification() throws {
        let prompt = try #require(HookEventParser.parse(data(#"{"session_id":"s1","hook_event_name":"UserPromptSubmit","prompt":"fix the bug"}"#), now: now))
        #expect(prompt.kind == .userPromptSubmit)
        #expect(prompt.prompt == "fix the bug")

        let note = try #require(HookEventParser.parse(data(#"{"session_id":"s1","hook_event_name":"Notification","message":"Claude needs your permission to use Bash","notification_type":"permission_prompt"}"#), now: now))
        #expect(note.kind == .notification)
        #expect(note.notificationType == "permission_prompt")
    }

    @Test func rejectsMissingSessionOrGarbage() {
        #expect(HookEventParser.parse(data(#"{"hook_event_name":"Stop"}"#), now: now) == nil)
        #expect(HookEventParser.parse(data("not json"), now: now) == nil)
    }

    @Test func unknownEventNameMapsToOther() throws {
        let event = try #require(HookEventParser.parse(data(#"{"session_id":"s1","hook_event_name":"PreCompact"}"#), now: now))
        #expect(event.kind == .other)
    }

    @Test func parsesSubagentLifecycleWithAgentId() throws {
        let start = try #require(HookEventParser.parse(data(#"{"session_id":"s1","hook_event_name":"SubagentStart","agent_id":"a1","agent_type":"Explore"}"#), now: now))
        #expect(start.kind == .subagentStart)
        #expect(start.agentId == "a1")
        let stop = try #require(HookEventParser.parse(data(#"{"session_id":"s1","hook_event_name":"SubagentStop","agent_id":"a1"}"#), now: now))
        #expect(stop.kind == .subagentStop)
    }

    @Test func describesQuestionsPutToTheUser() throws {
        let raw = data(#"{"session_id":"s1","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which auth method?"}]}}"#)
        let event = try #require(HookEventParser.parse(raw, now: now))
        #expect(event.activity == "Asks: Which auth method?")
    }
}

@Suite struct StatuslineParserTests {
    @Test func parsesRateLimitsWithEpochAndIsoResets() throws {
        let raw = data(#"""
        {"session_id":"s1","model":{"display_name":"Opus 5.5"},"workspace":{"current_dir":"/Users/m/proj"},
         "rate_limits":{"five_hour":{"used_percentage":34.5,"resets_at":1800003600},
                        "seven_day":{"used_percentage":12,"resets_at":"2027-01-01T00:00:00Z"}}}
        """#)
        let input = try #require(StatuslineParser.parse(raw, now: now))
        let usage = try #require(input.usage)
        #expect(usage.fiveHour?.usedPercentage == 34.5)
        #expect(usage.fiveHour?.resetsAt == Date(timeIntervalSince1970: 1_800_003_600))
        #expect(usage.sevenDay?.usedPercentage == 12)
        #expect(usage.sevenDay?.resetsAt != nil)
        #expect(input.model == "Opus 5.5")
    }

    @Test func millisecondEpochIsNormalised() throws {
        let raw = data(#"{"rate_limits":{"five_hour":{"used_percentage":1,"resets_at":1800003600000}}}"#)
        let usage = try #require(StatuslineParser.parse(raw, now: now)?.usage)
        #expect(usage.fiveHour?.resetsAt == Date(timeIntervalSince1970: 1_800_003_600))
    }

    @Test func missingRateLimitsGivesNilUsage() throws {
        let input = try #require(StatuslineParser.parse(data(#"{"session_id":"s1"}"#), now: now))
        #expect(input.usage == nil)
    }

    @Test func rendersCompactLine() {
        let input = StatuslineInput(
            sessionId: "s1", model: "Opus 5.5", cwd: "/Users/m/proj",
            usage: UsageSnapshot(fiveHour: UsageWindow(usedPercentage: 34.4, resetsAt: nil), sevenDay: UsageWindow(usedPercentage: 12, resetsAt: nil), updatedAt: now)
        )
        #expect(StatuslineParser.render(input) == "Opus 5.5 · proj · 5h 34% · wk 12%")
    }
}

@Suite struct RegistryEntryTests {
    @Test func parsesSessionFile() throws {
        let raw = data(#"{"pid":29806,"sessionId":"bf10","cwd":"/p","startedAt":1797682027546,"kind":"interactive","name":"Widget","status":"busy","statusUpdatedAt":1797682135090}"#)
        let entry = try #require(RegistryEntry.parse(raw))
        #expect(entry.pid == 29806)
        #expect(entry.sessionId == "bf10")
        #expect(entry.status == "busy")
        #expect(entry.isInteractive)
        #expect(entry.statusUpdatedAt == Date(timeIntervalSince1970: 1_797_682_135.090))
    }

    @Test func rejectsIncompleteFile() {
        #expect(RegistryEntry.parse(data(#"{"pid":1}"#)) == nil)
    }
}

@Suite struct WireCodecTests {
    @Test func roundTripsMessages() throws {
        let event = HookEvent(kind: .stop, sessionId: "s1", at: now)
        let decoded = try #require(WireCodec.decode(WireCodec.encode(.hook(event))))
        #expect(decoded == .hook(event))
    }
}

@Suite struct DurationFormatterTests {
    @Test func formatsCompactly() {
        #expect(DurationFormatter.short(42) == "42s")
        #expect(DurationFormatter.short(192) == "3m 12s")
        #expect(DurationFormatter.short(7_980) == "2h 13m")
        #expect(DurationFormatter.short(356_400) == "4d 3h")
        #expect(DurationFormatter.short(-5) == "0s")
    }
}
