// Self-check for Core.cs, mirroring macos/Tests/SeshicatorCoreTests. Run by build.ps1.
using System;
using System.Collections.Generic;
using System.Linq;

namespace Seshicator
{
    using JsonObject = Dictionary<string, object>;

    static class Tests
    {
        static readonly DateTime T0 = new DateTime(2027, 1, 15, 8, 0, 0, DateTimeKind.Utc);
        static int failures;

        static void Check(string name, bool ok)
        {
            if (ok) return;
            failures++;
            Console.Error.WriteLine("FAIL " + name);
        }

        static void Equal(string name, object actual, object expected)
        {
            Check(name + ": got <" + actual + ">, expected <" + expected + ">", Equals(actual, expected));
        }

        static int Main()
        {
            Formatting();
            Parsing();
            Reducing();
            Subagents();
            Registry();
            FocusTicks();
            Forecasts();
            Settings();
            Fullscreen();
            Console.WriteLine(failures == 0 ? "All tests passed." : failures + " test(s) failed.");
            return failures == 0 ? 0 : 1;
        }

        static string Describe(string tool, string input) { return Format.Describe(tool, Json.Parse(input)); }

        static void Formatting()
        {
            Equal("bash description", Describe("Bash", @"{""command"":""npm test"",""description"":""Run unit tests""}"), "Run unit tests");
            Equal("bash command", Describe("Bash", @"{""command"":""npm test\necho done""}"), "$ npm test");
            Equal("windows path", Describe("Edit", @"{""file_path"":""C:\\a b\\App.cs""}"), "Editing App.cs");
            Equal("unix path", Describe("Read", @"{""file_path"":""/a/b/App.swift""}"), "Reading App.swift");
            Equal("grep", Describe("Grep", @"{""pattern"":""TODO""}"), "Searching for “TODO”");
            Equal("fetch", Describe("WebFetch", @"{""url"":""https://example.com/x""}"), "Fetching example.com");
            Equal("fetch bad url", Describe("WebFetch", @"{}"), "Fetching a page");
            Equal("mcp", Describe("mcp__github__create_issue", "{}"), "github › create issue");
            Equal("unknown", Describe("Frobnicate", "{}"), "Frobnicate");
            Equal("no input", Format.Describe("Read", null), "Reading a file");
            Equal("truncated", Format.OneLine(new string('a', 300)), new string('a', 89) + "…");
            Equal("first line", Format.OneLine("  a\n  b  "), "a");
            Equal("durations", string.Join(",", new[] { 42, 192, 7980, 356400, -5 }.Select(s => Format.Duration(TimeSpan.FromSeconds(s)))),
                "42s,3m 12s,2h 13m,4d 3h,0s");
        }

        static void Parsing()
        {
            var e = HookEvent.Parse(@"{""session_id"":""s1"",""cwd"":""/p"",""hook_event_name"":""PreToolUse"",""tool_name"":""AskUserQuestion"",""tool_input"":{""questions"":[{""question"":""Which?""}]}}", T0);
            Equal("event kind", e.Kind, EventKind.PreToolUse);
            Equal("event activity", e.Activity, "Asks: Which?");
            var back = HookEvent.FromJson(Json.Parse(Json.Write(e.ToJson())));
            Check("event round trip", back.Kind == e.Kind && back.Activity == e.Activity && Math.Abs((back.At - e.At).TotalSeconds) < 0.001);
            Check("rejects missing session", HookEvent.Parse(@"{""hook_event_name"":""Stop""}", T0) == null);
            Check("rejects garbage", HookEvent.Parse("not json", T0) == null);
            Equal("unknown event", HookEvent.Parse(@"{""session_id"":""s1"",""hook_event_name"":""PreCompact""}", T0).Kind, EventKind.Other);

            var line = Statusline.Parse(@"{""model"":{""display_name"":""Opus 5.5""},""workspace"":{""current_dir"":""C:\\m\\proj""},
                ""rate_limits"":{""five_hour"":{""used_percentage"":34.4,""resets_at"":1800003600000},""seven_day"":{""used_percentage"":12,""resets_at"":""2027-01-15T09:00:00Z""}}}", T0);
            Equal("status line", line.Render(), "Opus 5.5 · proj · 5h 34% · wk 12%");
            Equal("epoch ms reset", line.Usage.FiveHour.ResetsAt, T0.AddHours(1));
            Equal("iso reset", line.Usage.SevenDay.ResetsAt, T0.AddHours(1));
            Equal("usage round trip", Usage.Parse(Json.Parse(Json.Write(line.Usage.ToJson())), DateTime.MinValue).UpdatedAt, T0);
            Check("no rate limits", Statusline.Parse("{}", T0).Usage == null);
            Equal("json writer", Json.Write(Json.Parse(@"{""a"":[1,2.5,null,true],""b"":""x && y > 'z' \u0001"",""c"":{}}")),
                "{\n  \"a\": [\n    1,\n    2.5,\n    null,\n    true\n  ],\n  \"b\": \"x && y > 'z' \\u0001\",\n  \"c\": {}\n}");
        }

        static State On(State state, EventKind kind, double at, string id = "s1", string tool = null, string text = null, string type = null, string agent = null)
        {
            return Reducer.Apply(new HookEvent
            {
                Kind = kind, SessionId = id, Cwd = "/p/" + id, Tool = tool, Activity = tool == null ? null : text, Prompt = text,
                Message = text, NotificationType = type, AgentId = agent, At = T0.AddSeconds(at),
            }, state);
        }

        static State Merge(State state, double now, params RegistryEntry[] entries) { return Reducer.Merge(entries, state, T0.AddSeconds(now)); }

        static RegistryEntry Entry(string id, string status = "idle", double at = 0)
        {
            return new RegistryEntry { Pid = 1, SessionId = id, Cwd = "/p/" + id, Name = "Session " + id, Status = status, StatusUpdatedAt = T0.AddSeconds(at) };
        }

        static void Reducing()
        {
            var working = On(On(new State(), EventKind.UserPromptSubmit, 0, text: "fix it"), EventKind.PreToolUse, 1, tool: "Read", text: "Reading a");
            var s = working.Find("s1");
            Check("working", s.Phase == Phase.Working && s.Activity == "Reading a" && s.LastPrompt == "fix it" && s.History.Length == 1);

            var done = On(working, EventKind.Stop, 30);
            Equal("done", done.Find("s1").Phase, Phase.Done);
            Equal("transition time", done.Find("s1").PhaseChangedAt, T0.AddSeconds(30));
            Equal("input state untouched", working.Find("s1").Phase, Phase.Working);

            var waiting = On(working, EventKind.Notification, 2, text: "Needs permission", type: "permission_prompt");
            Equal("permission waits", waiting.Find("s1").Phase, Phase.Waiting);
            Equal("idle prompt ignored", On(done, EventKind.Notification, 60, type: "idle_prompt").Find("s1").Phase, Phase.Done);
            Equal("resumes", On(waiting, EventKind.PostToolUse, 3, tool: "Bash").Find("s1").Phase, Phase.Working);
            Equal("question waits", On(working, EventKind.PreToolUse, 3, tool: "AskUserQuestion", text: "Asks").Find("s1").Phase, Phase.Waiting);
            Check("session end", On(working, EventKind.SessionEnd, 3).Find("s1") == null);

            var many = Enumerable.Range(0, 20).Aggregate(new State(), (st, i) => On(st, EventKind.PreToolUse, i, tool: "Read", text: "step " + i));
            Equal("history capped", many.Find("s1").History.Length, Reducer.HistoryLimit);
            Equal("history keeps newest", many.Find("s1").History.Last().Text, "step 19");

            var newer = new State { Usage = new Usage { UpdatedAt = T0.AddSeconds(10) } };
            Check("older usage ignored", Reducer.Apply(new Usage { UpdatedAt = T0 }, newer) == newer);
        }

        static void Subagents()
        {
            var state = On(On(new State(), EventKind.SubagentStart, 1, agent: "a1"), EventKind.SubagentStart, 2, agent: "a2");
            Equal("subagent stop by id", string.Join(",", On(state, EventKind.SubagentStop, 3, agent: "a2").Find("s1").Subagents), "a1");
            var none = On(On(On(state, EventKind.SubagentStop, 3), EventKind.SubagentStop, 4), EventKind.SubagentStop, 5);
            Equal("subagent stop without id", none.Find("s1").Subagents.Length, 0);
            Check("busy after turn ends", On(state, EventKind.Stop, 5).Find("s1").IsBusy);
            Equal("session start clears", On(state, EventKind.SessionStart, 5).Find("s1").Subagents.Length, 0);
            Equal("interrupt clears", Merge(state, 11, Entry("s1", at: 10)).Find("s1").Subagents.Length, 0);
            Equal("stale registry keeps", Merge(state, 11, Entry("s1", at: 0)).Find("s1").Subagents.Length, 2);
        }

        static void Registry()
        {
            var parsed = RegistryEntry.Parse(@"{""pid"":29806,""sessionId"":""bf10"",""procStart"":""134424993167585944"",""startedAt"":1797682027546,""kind"":""interactive"",""status"":""busy""}");
            Check("registry entry", parsed.Pid == 29806 && parsed.IsInteractive && parsed.Phase == Phase.Working && parsed.ProcStart > 1e17);
            Check("incomplete entry", RegistryEntry.Parse(@"{""pid"":1}") == null);

            var hooks = On(new State(), EventKind.PreToolUse, 0, tool: "Bash", text: "x");
            var merged = Merge(hooks, 60, Entry("new", "busy"));
            Check("creates live, drops stale", merged.Find("new").IsLive && merged.Find("new").Phase == Phase.Working && merged.Find("s1") == null);
            Check("keeps recent hook-only", !Merge(hooks, 1).Find("s1").IsLive);
            Equal("interrupt goes idle", Merge(hooks, 11, Entry("s1", at: 10)).Find("s1").Phase, Phase.Idle);
            Equal("older status ignored", Merge(hooks, 11, Entry("s1", at: -10)).Find("s1").Phase, Phase.Working);
            var waiting = On(hooks, EventKind.Notification, 1, text: "perm", type: "permission_prompt");
            Equal("registry never clears waiting", Merge(waiting, 11, Entry("s1", at: 10)).Find("s1").Phase, Phase.Waiting);

            var two = Merge(On(On(new State(), EventKind.Stop, 5, "a"), EventKind.PreToolUse, 1, "b", "Read", "x"), 6, Entry("a"), Entry("b"));
            Equal("working before done", Reducer.Visible(two)[0].Id, "b");
            Equal("waiting first", Reducer.Visible(On(two, EventKind.Notification, 7, "a", type: "permission_prompt"))[0].Id, "a");
        }

        static Session S(string id, Phase phase, params string[] agents) { return new Session { Id = id, Phase = phase, Subagents = agents, IsLive = true }; }

        static int Run(Focus focus, Session session, int from, int to)
        {
            return Enumerable.Range(from, to - from + 1).Count(i => focus.Tick(new[] { session }, T0.AddSeconds(i), 60));
        }

        static void FocusTicks()
        {
            Check("needs you: finished", Focus.NeedsYou(new[] { S("a", Phase.Working), S("b", Phase.Done) }));
            Check("needs you: stray idle", !Focus.NeedsYou(new[] { S("a", Phase.Working), S("b", Phase.Idle) }));
            Check("needs you: nothing", Focus.NeedsYou(new Session[0]));
            Check("needs you: subagents", !Focus.NeedsYou(new[] { S("a", Phase.Done, "x") }));
            Equal("nudges each interval", Run(new Focus(T0, null), S("a", Phase.Done), 1, 181), 3);
            Equal("no nudge while working", Run(new Focus(T0, null), S("a", Phase.Working), 1, 300), 0);

            var focus = new Focus(T0, new Usage { FiveHour = new UsageWindow { Used = 12 } });
            Run(focus, S("a", Phase.Working), 1, 10);
            Run(focus, S("a", Phase.Done), 11, 41);
            Run(focus, S("a", Phase.Working), 42, 50);
            Equal("average handoff", focus.AverageHandoff, TimeSpan.FromSeconds(31));
            Equal("turns", focus.TurnsCompleted, 1);
            Equal("busy", focus.BusySeconds, 19.0);
            Equal("baseline", focus.Baseline.Percent, 12.0);
            Run(focus, S("a", Phase.Working), 3600, 3600);
            Equal("sleep gap capped", focus.BusySeconds, 24.0);
        }

        static Forecast Project(double used, double? resetHours, double? basePercent = null, double baseHours = 0)
        {
            var window = new UsageWindow { Used = used, ResetsAt = resetHours == null ? (DateTime?)null : T0.AddHours(resetHours.Value) };
            var baseline = basePercent == null ? null : new UsageSample { Percent = basePercent.Value, At = T0.AddHours(baseHours) };
            return Forecast.Project(window, Forecast.FiveHours, baseline, T0);
        }

        static void Forecasts()
        {
            var hit = Project(50, 3);
            Check("hits limit", hit.Projection == Projection.HitsLimit && hit.LimitAt == T0.AddHours(2) && !hit.AtFocusPace);
            Equal("stays under", Math.Round(Project(20, 3).PercentAtReset, 6), 50.0);
            var focus = Project(50, 3, 40, -0.5);
            Check("focus pace", focus.AtFocusPace && focus.Projection == Projection.HitsLimit && focus.LimitAt == T0.AddHours(2.5));
            Check("baseline before window", !Project(20, 3, 90, -3).AtFocusPace);
            Check("fresh baseline", !Project(20, 3, 19, -1 / 60.0).AtFocusPace);
            Equal("at limit", Project(100, 1).Projection, Projection.AtLimit);
            Equal("no reset", Project(10, null).Projection, Projection.Unknown);
            Equal("just opened", Project(1, 5 - 30 / 3600.0).Projection, Projection.Unknown);
            Equal("flat pace", Project(30, 3, 30, -1).PercentAtReset, 30.0);
        }

        static WindowInfo Win(int left, int top, int right, int bottom, bool titleBar = false)
        {
            return new WindowInfo { Left = left, Top = top, Right = right, Bottom = bottom, HasTitleBar = titleBar };
        }

        static void Fullscreen()
        {
            var screen = Win(0, 0, 1920, 1080);
            Func<WindowInfo[], bool> covered = windows => FullscreenDetector.IsCovered(screen, windows);
            var video = Win(0, 0, 1920, 1080);
            Check("fullscreen video", covered(new[] { video }));
            Check("fullscreen store app keeps its title bar style", covered(new[] { Win(0, 0, 1920, 1080, true) }));
            Check("no windows", !covered(new WindowInfo[0]));
            Check("maximized", !covered(new[] { Win(-8, -8, 1928, 1048, true) }));
            Check("maximized, auto-hiding taskbar", !covered(new[] { Win(-8, -8, 1928, 1088, true) }));
            Check("video on another screen", !covered(new[] { Win(1920, 0, 3840, 1080) }));
            Check("small window over the video", covered(new[] { Win(100, 300, 700, 800, true), video }));
            Check("video behind a maximized window", !covered(new[] { Win(-8, -8, 1928, 1048, true), video }));
            Check("across both screens", covered(new[] { Win(0, 0, 3840, 1080) }));
        }

        static string Commands(JsonObject settings, string name)
        {
            return string.Join(",", (Json.List(Json.Obj(settings, "hooks"), name) ?? new object[0])
                .SelectMany(g => Json.List((JsonObject)g, "hooks")).Select(h => Json.Str((JsonObject)h, "command")));
        }

        static void Settings()
        {
            const string hook = @"C:\u\.seshicator\bin\seshicator-hook.exe";
            const string foreign = @"{""model"":""opus"",""hooks"":{""Stop"":[{""matcher"":""x"",""hooks"":[{""type"":""command"",""command"":""say done""}]}]}}";
            var original = Json.Parse(foreign);
            var twice = SettingsInstaller.Install(SettingsInstaller.Install(original, hook), hook);
            foreach (var name in SettingsInstaller.Events)
                Equal("install " + name, Commands(twice, name), name == "Stop" ? "say done," + hook : hook);
            Equal("statusline", Json.Str(Json.Obj(twice, "statusLine"), "command"), "C:/u/.seshicator/bin/seshicator-hook.exe statusline");
            Equal("uninstall restores", Json.Write(SettingsInstaller.Uninstall(twice)), Json.Write(Json.Parse(foreign)));
            Equal("input untouched", Json.Write(original), Json.Write(Json.Parse(foreign)));

            var own = SettingsInstaller.Install(Json.Parse(@"{""statusLine"":{""command"":""my-line""}}"), hook);
            Equal("foreign statusline kept", Json.Str(Json.Obj(own, "statusLine"), "command"), "my-line");
        }
    }
}
