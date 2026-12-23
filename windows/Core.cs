// Pure logic: parsing, state reduction, formatting. Port of macos/Sources/SeshicatorCore; keep the two in step.
// C# 5 only: built with the compiler that ships inside Windows (see build.ps1).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;

namespace Seshicator
{
    using JsonObject = Dictionary<string, object>;

    // MARK: Models

    public enum Phase { Idle, Working, Waiting, Done }

    /// Names match Claude Code's hook_event_name values.
    public enum EventKind
    {
        Other, SessionStart, UserPromptSubmit, PreToolUse, PostToolUse, Notification, Stop, SessionEnd, SubagentStart, SubagentStop
    }

    public sealed class ActivityEntry
    {
        public string Text, Tool;
        public DateTime At;
    }

    /// Treated as immutable: the reducer changes copies only.
    public sealed class Session
    {
        public string Id, Cwd = "", Name, Activity, LastPrompt;
        public Phase Phase;
        public DateTime? StartedAt;
        public DateTime UpdatedAt, PhaseChangedAt;
        public ActivityEntry[] History = new ActivityEntry[0];
        /// Ids of subagents started but not yet stopped (foreground or background).
        public string[] Subagents = new string[0];
        /// True once any hook event arrived (hooks are more precise than the registry).
        public bool HasHookData;
        /// True while the session appears in Claude Code's live session registry.
        public bool IsLive;

        public string ProjectName { get { return Format.LastPathComponent(Cwd); } }
        public string Title { get { return Name ?? ProjectName; } }
        /// Claude is doing something: its own turn, or subagents that outlive the turn.
        public bool IsBusy { get { return Phase == Phase.Working || Subagents.Length > 0; } }

        public Session Copy() { return (Session)MemberwiseClone(); }

        /// Copy with a new phase, stamping the transition time only when the phase actually changes.
        public Session To(Phase phase, DateTime at)
        {
            var copy = Copy();
            if (copy.Phase != phase) { copy.Phase = phase; copy.PhaseChangedAt = at; }
            return copy;
        }
    }

    public sealed class UsageWindow
    {
        public double Used;
        public DateTime? ResetsAt;
    }

    public sealed class Usage
    {
        public UsageWindow FiveHour, SevenDay;
        public DateTime UpdatedAt;

        public JsonObject ToJson()
        {
            var json = new JsonObject { { "updatedAt", Json.Epoch(UpdatedAt) } };
            if (FiveHour != null) json["five_hour"] = WindowJson(FiveHour);
            if (SevenDay != null) json["seven_day"] = WindowJson(SevenDay);
            return json;
        }

        static JsonObject WindowJson(UsageWindow window)
        {
            var json = new JsonObject { { "used_percentage", window.Used } };
            if (window.ResetsAt != null) json["resets_at"] = Json.Epoch(window.ResetsAt.Value);
            return json;
        }

        /// Reads Claude Code's `rate_limits` object, and our own ToJson form of it.
        public static Usage Parse(JsonObject limits, DateTime now)
        {
            if (limits == null) return null;
            var usage = new Usage
            {
                FiveHour = ParseWindow(Json.Obj(limits, "five_hour")),
                SevenDay = ParseWindow(Json.Obj(limits, "seven_day")),
                UpdatedAt = Json.Date(limits, "updatedAt") ?? now,
            };
            return usage.FiveHour == null && usage.SevenDay == null ? null : usage;
        }

        static UsageWindow ParseWindow(JsonObject json)
        {
            var used = Json.Num(json, "used_percentage") ?? Json.Num(json, "utilization");
            return used == null ? null : new UsageWindow { Used = used.Value, ResetsAt = Json.Date(json, "resets_at") };
        }
    }

    public sealed class State
    {
        public Dictionary<string, Session> Sessions = new Dictionary<string, Session>();
        public Usage Usage;

        public State Copy() { return new State { Sessions = new Dictionary<string, Session>(Sessions), Usage = Usage }; }
        public Session Find(string id) { Session s; return Sessions.TryGetValue(id, out s) ? s : null; }
    }

    // MARK: JSON

    public static class Json
    {
        static readonly DateTime UnixEpoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);

        /// Null for anything that is not a JSON object.
        public static JsonObject Parse(string text)
        {
            var parser = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 1000 };
            try { return parser.DeserializeObject(text) as JsonObject; }
            catch (ArgumentException) { return null; }
            catch (InvalidOperationException) { return null; }
        }

        static object Get(JsonObject json, string key)
        {
            object value;
            return json != null && json.TryGetValue(key, out value) ? value : null;
        }

        public static string Str(JsonObject json, string key) { return Get(json, key) as string; }
        public static JsonObject Obj(JsonObject json, string key) { return Get(json, key) as JsonObject; }
        public static object[] List(JsonObject json, string key) { return Get(json, key) as object[]; }

        public static double? Num(JsonObject json, string key)
        {
            var value = Get(json, key);
            double number;
            if (value is string)
                return double.TryParse((string)value, NumberStyles.Float, CultureInfo.InvariantCulture, out number) ? number : (double?)null;
            return value is int || value is long || value is decimal || value is double
                ? Convert.ToDouble(value, CultureInfo.InvariantCulture) : (double?)null;
        }

        /// Accepts epoch seconds, epoch milliseconds, or ISO-8601 strings.
        public static DateTime? Date(JsonObject json, string key)
        {
            var number = Num(json, key);
            if (number != null)
            {
                var seconds = number.Value > 1e12 ? number.Value / 1000 : number.Value;
                return Math.Abs(seconds) < 1e11 ? UnixEpoch.AddTicks((long)(seconds * TimeSpan.TicksPerSecond)) : (DateTime?)null;
            }
            DateTime date;
            return DateTime.TryParse(Str(json, key), CultureInfo.InvariantCulture,
                DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out date) ? date : (DateTime?)null;
        }

        public static double Epoch(DateTime date) { return (date - UnixEpoch).TotalSeconds; }

        /// Pretty-printed. JavaScriptSerializer's own writer turns every & > ' into \u escapes, which would
        /// make the user's settings.json unreadable.
        public static string Write(object value)
        {
            var text = new StringBuilder();
            Write(text, value, "\n");
            return text.ToString();
        }

        static void Write(StringBuilder text, object value, string newline)
        {
            if (value == null) text.Append("null");
            else if (value is string) WriteString(text, (string)value);
            else if (value is bool) text.Append((bool)value ? "true" : "false");
            else if (value is double) text.Append(((double)value).ToString("R", CultureInfo.InvariantCulture));
            else if (value is JsonObject)
                WriteItems(text, '{', '}', newline, (JsonObject)value, pair =>
                {
                    WriteString(text, pair.Key);
                    text.Append(": ");
                    Write(text, pair.Value, newline + "  ");
                });
            else if (value is object[])
                WriteItems(text, '[', ']', newline, (object[])value, item => Write(text, item, newline + "  "));
            else text.Append(Convert.ToString(value, CultureInfo.InvariantCulture));
        }

        static void WriteItems<T>(StringBuilder text, char open, char close, string newline, ICollection<T> items, Action<T> write)
        {
            text.Append(open);
            var first = true;
            foreach (var item in items)
            {
                text.Append(first ? "" : ",").Append(newline).Append("  ");
                write(item);
                first = false;
            }
            if (!first) text.Append(newline);
            text.Append(close);
        }

        static void WriteString(StringBuilder text, string value)
        {
            text.Append('"');
            foreach (var c in value)
            {
                if (c == '"' || c == '\\') text.Append('\\').Append(c);
                else if (c == '\n') text.Append("\\n");
                else if (c == '\r') text.Append("\\r");
                else if (c == '\t') text.Append("\\t");
                else if (c < ' ' || char.IsSurrogate(c)) text.Append("\\u").Append(((int)c).ToString("x4"));
                else text.Append(c);
            }
            text.Append('"');
        }
    }

    // MARK: Text

    public static class Format
    {
        public const int MaxLength = 90;

        /// Turns a tool call into a short, human one-liner ("Editing App.swift").
        public static string Describe(string tool, JsonObject input) { return OneLine(Raw(tool, input)); }

        static string Raw(string tool, JsonObject input)
        {
            Func<string, string> get = key => { var s = Json.Str(input, key); return string.IsNullOrEmpty(s) ? null : s; };
            Func<string, string, string> with = (prefix, key) => get(key) == null ? null : prefix + get(key);
            var file = get("file_path") == null ? "a file" : LastPathComponent(get("file_path"));
            switch (tool)
            {
                case "Bash":
                case "PowerShell":
                    return get("description") ?? (get("command") == null ? "Running a command" : "$ " + FirstLine(get("command")));
                case "Read": return "Reading " + file;
                case "Edit":
                case "MultiEdit": return "Editing " + file;
                case "Write": return "Writing " + file;
                case "NotebookEdit": return "Editing notebook";
                case "Grep": return get("pattern") == null ? "Searching code" : "Searching for “" + get("pattern") + "”";
                case "Glob": return with("Finding ", "pattern") ?? "Finding files";
                case "WebSearch": return with("Searching web: ", "query") ?? "Searching the web";
                case "WebFetch":
                    Uri uri;
                    return Uri.TryCreate(get("url"), UriKind.Absolute, out uri) && uri.Host != "" ? "Fetching " + uri.Host : "Fetching a page";
                case "Task":
                case "Agent": return with("Agent: ", "description") ?? "Running an agent";
                case "TodoWrite": return "Updating todo list";
                case "AskUserQuestion":
                    var first = (Json.List(input, "questions") ?? new object[0]).FirstOrDefault() as JsonObject;
                    var question = Json.Str(first, "question");
                    return question == null ? "Asking you a question" : "Asks: " + question;
                case "ExitPlanMode": return "Plan ready for review";
                case "Skill": return with("Using skill ", "skill") ?? "Using a skill";
                default: return Mcp(tool) ?? tool;
            }
        }

        /// "mcp__github__create_issue" -> "github › create issue"
        static string Mcp(string tool)
        {
            var parts = tool.Split(new[] { "__" }, StringSplitOptions.None);
            return parts.Length < 3 || parts[0] != "mcp" ? null
                : parts[1] + " › " + string.Join(" ", parts.Skip(2)).Replace('_', ' ');
        }

        static string FirstLine(string text)
        {
            return text.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? text;
        }

        /// First non-empty line, whitespace-collapsed, truncated with an ellipsis.
        public static string OneLine(string text)
        {
            if (text == null) return null;
            var line = text.Split('\r', '\n').FirstOrDefault(l => l.Trim() != "") ?? "";
            line = string.Join(" ", line.Split((char[])null, StringSplitOptions.RemoveEmptyEntries));
            if (line.Length <= MaxLength) return line;
            var cut = char.IsHighSurrogate(line[MaxLength - 2]) ? MaxLength - 2 : MaxLength - 1;
            return line.Substring(0, cut) + "…";
        }

        /// Not Path.GetFileName: that throws on characters Claude Code may legitimately send.
        public static string LastPathComponent(string path)
        {
            var trimmed = path.TrimEnd('/', '\\');
            return trimmed == "" ? path : trimmed.Substring(trimmed.LastIndexOfAny(new[] { '/', '\\' }) + 1);
        }

        /// "42s", "3m 12s", "2h 13m", "4d 3h"
        public static string Duration(TimeSpan span)
        {
            var t = span < TimeSpan.Zero ? TimeSpan.Zero : span;
            if (t.Days > 0) return t.Days + "d " + t.Hours + "h";
            if (t.Hours > 0) return t.Hours + "h " + t.Minutes + "m";
            if (t.Minutes > 0) return t.Minutes + "m " + t.Seconds + "s";
            return t.Seconds + "s";
        }

        /// Half rounds up, as on the Mac; Math.Round alone would round halves to even.
        public static string Percent(double value) { return (int)Math.Round(value, MidpointRounding.AwayFromZero) + "%"; }
    }

    // MARK: Hook events

    /// Compact form of a hook payload. Built inside the hook process so that large tool
    /// inputs (file contents, diffs) never leave it.
    public sealed class HookEvent
    {
        public EventKind Kind;
        public string SessionId, Cwd, Tool, Activity, Prompt, Message, NotificationType, AgentId;
        public DateTime At;

        /// Null for anything that is not a usable hook payload.
        public static HookEvent Parse(string text, DateTime now)
        {
            var json = Json.Parse(text);
            var id = Json.Str(json, "session_id");
            var name = Json.Str(json, "hook_event_name");
            if (string.IsNullOrEmpty(id) || name == null) return null;
            var tool = Json.Str(json, "tool_name");
            return new HookEvent
            {
                Kind = ParseKind(name),
                SessionId = id,
                Cwd = Json.Str(json, "cwd"),
                Tool = tool,
                Activity = tool == null ? null : Format.Describe(tool, Json.Obj(json, "tool_input")),
                Prompt = Format.OneLine(Json.Str(json, "prompt")),
                Message = Format.OneLine(Json.Str(json, "message")),
                NotificationType = Json.Str(json, "notification_type"),
                AgentId = Json.Str(json, "agent_id"),
                At = now,
            };
        }

        static EventKind ParseKind(string name)
        {
            return Enum.IsDefined(typeof(EventKind), name) ? (EventKind)Enum.Parse(typeof(EventKind), name) : EventKind.Other;
        }

        public JsonObject ToJson()
        {
            return new JsonObject
            {
                { "kind", Kind.ToString() }, { "sessionId", SessionId }, { "cwd", Cwd }, { "tool", Tool }, { "activity", Activity },
                { "prompt", Prompt }, { "message", Message }, { "notificationType", NotificationType }, { "agentId", AgentId },
                { "at", Json.Epoch(At) },
            };
        }

        public static HookEvent FromJson(JsonObject json)
        {
            var at = Json.Date(json, "at");
            if (Json.Str(json, "sessionId") == null || Json.Str(json, "kind") == null || at == null) return null;
            return new HookEvent
            {
                Kind = ParseKind(Json.Str(json, "kind")), SessionId = Json.Str(json, "sessionId"), Cwd = Json.Str(json, "cwd"),
                Tool = Json.Str(json, "tool"), Activity = Json.Str(json, "activity"), Prompt = Json.Str(json, "prompt"),
                Message = Json.Str(json, "message"), NotificationType = Json.Str(json, "notificationType"),
                AgentId = Json.Str(json, "agentId"), At = at.Value,
            };
        }
    }

    /// The parts of Claude Code's statusline JSON the widget cares about.
    public sealed class Statusline
    {
        public string Model, Cwd;
        public Usage Usage;

        public static Statusline Parse(string text, DateTime now)
        {
            var json = Json.Parse(text);
            if (json == null) return null;
            var model = Json.Obj(json, "model");
            return new Statusline
            {
                Model = Json.Str(model, "display_name") ?? Json.Str(model, "id"),
                Cwd = Json.Str(Json.Obj(json, "workspace"), "current_dir") ?? Json.Str(json, "cwd"),
                Usage = Usage.Parse(Json.Obj(json, "rate_limits"), now),
            };
        }

        /// The line Claude Code shows under the prompt: "Opus 5.5 · proj · 5h 34% · wk 12%".
        public string Render()
        {
            var fiveHour = Usage == null ? null : Usage.FiveHour;
            var week = Usage == null ? null : Usage.SevenDay;
            return string.Join(" · ", new[]
            {
                Model,
                Cwd == null ? null : Format.LastPathComponent(Cwd),
                fiveHour == null ? null : "5h " + Format.Percent(fiveHour.Used),
                week == null ? null : "wk " + Format.Percent(week.Used),
            }.Where(part => part != null));
        }
    }

    /// One `~/.claude/sessions/<pid>.json` file: Claude Code's own record of a live session.
    /// Undocumented format, so every field except pid/sessionId is optional.
    public sealed class RegistryEntry
    {
        public int Pid;
        public string SessionId, Cwd = "", Name, Status, Kind;
        public DateTime? StartedAt, StatusUpdatedAt;
        /// Process creation time as a Windows FILETIME; tells a live session from a reused PID.
        public double? ProcStart;

        /// Terminal sessions only; skips SDK / `claude -p` style runs.
        public bool IsInteractive { get { return Kind == null || Kind == "interactive"; } }

        public Phase? Phase
        {
            get { return Status == "busy" ? Seshicator.Phase.Working : Status == "idle" ? Seshicator.Phase.Idle : (Phase?)null; }
        }

        public static RegistryEntry Parse(string text)
        {
            var json = Json.Parse(text);
            var pid = Json.Num(json, "pid");
            var id = Json.Str(json, "sessionId");
            if (pid == null || id == null) return null;
            return new RegistryEntry
            {
                Pid = (int)pid.Value, SessionId = id, Cwd = Json.Str(json, "cwd") ?? "", Name = Json.Str(json, "name"),
                Status = Json.Str(json, "status"), Kind = Json.Str(json, "kind"), StartedAt = Json.Date(json, "startedAt"),
                StatusUpdatedAt = Json.Date(json, "statusUpdatedAt") ?? Json.Date(json, "updatedAt"),
                ProcStart = Json.Num(json, "procStart"),
            };
        }
    }

    // MARK: Reducer

    /// Pure state transitions. Every function returns a new state; inputs are never modified.
    public static class Reducer
    {
        public const int HistoryLimit = 8;
        /// How long a hook-only session survives without appearing in the registry.
        static readonly TimeSpan RegistryGrace = TimeSpan.FromSeconds(5);

        public static State Apply(HookEvent e, State state)
        {
            var next = state.Copy();
            if (e.Kind == EventKind.SessionEnd)
            {
                next.Sessions.Remove(e.SessionId);
                return next;
            }
            var session = Transition(state.Find(e.SessionId) ?? new Session
            {
                Id = e.SessionId, Cwd = e.Cwd ?? "", StartedAt = e.At, UpdatedAt = e.At, PhaseChangedAt = e.At,
            }, e);
            session.UpdatedAt = e.At;
            session.HasHookData = true;
            if (!string.IsNullOrEmpty(e.Cwd)) session.Cwd = e.Cwd;
            next.Sessions[e.SessionId] = session;
            return next;
        }

        /// Always returns a copy.
        static Session Transition(Session session, HookEvent e)
        {
            Session next;
            switch (e.Kind)
            {
                case EventKind.SessionStart:
                    next = session.To(Phase.Idle, e.At);
                    next.Activity = null;
                    next.Subagents = new string[0];
                    return next;
                case EventKind.SubagentStart:
                    next = session.Copy();
                    next.Subagents = session.Subagents.Concat(new[] { e.AgentId ?? Guid.NewGuid().ToString() }).ToArray();
                    return next;
                case EventKind.SubagentStop:
                    // Drops that subagent, or the oldest one when the id is missing or unknown.
                    next = session.Copy();
                    var index = Math.Max(Array.IndexOf(session.Subagents, e.AgentId), 0);
                    next.Subagents = session.Subagents.Where((_, i) => i != index).ToArray();
                    return next;
                case EventKind.UserPromptSubmit:
                    next = session.To(Phase.Working, e.At);
                    next.Activity = "Thinking…";
                    next.LastPrompt = e.Prompt ?? session.LastPrompt;
                    return next;
                case EventKind.PreToolUse:
                    // These two block on the user mid-turn without emitting a Notification hook.
                    var blocks = e.Tool == "AskUserQuestion" || e.Tool == "ExitPlanMode";
                    next = session.To(blocks ? Phase.Waiting : Phase.Working, e.At);
                    next.Activity = e.Activity ?? e.Tool;
                    if (next.Activity != null)
                    {
                        var entry = new ActivityEntry { Text = next.Activity, Tool = e.Tool, At = e.At };
                        next.History = session.History.Skip(session.History.Length - HistoryLimit + 1).Concat(new[] { entry }).ToArray();
                    }
                    return next;
                case EventKind.PostToolUse:
                    return session.To(Phase.Working, e.At);
                case EventKind.Notification:
                    if (IsIdleNudge(e)) return session.Copy();
                    next = session.To(Phase.Waiting, e.At);
                    next.Activity = e.Message ?? "Needs your input";
                    return next;
                case EventKind.Stop:
                    return session.To(Phase.Done, e.At);
                default:
                    return session.Copy();
            }
        }

        /// The "Claude is waiting for your input" reminder fires after a turn already ended.
        static bool IsIdleNudge(HookEvent e)
        {
            return e.NotificationType == "idle_prompt"
                || (e.Message ?? "").IndexOf("waiting for your input", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        public static State Apply(Usage usage, State state)
        {
            if (state.Usage != null && state.Usage.UpdatedAt > usage.UpdatedAt) return state;
            var next = state.Copy();
            next.Usage = usage;
            return next;
        }

        /// Reconciles with the live-session registry, already filtered to alive, interactive processes.
        public static State Merge(IEnumerable<RegistryEntry> registry, State state, DateTime now)
        {
            var next = new State { Usage = state.Usage };
            foreach (var entry in registry) next.Sessions[entry.SessionId] = Reconcile(state.Find(entry.SessionId), entry, now);
            foreach (var session in state.Sessions.Values)
            {
                if (next.Sessions.ContainsKey(session.Id) || now - session.UpdatedAt >= RegistryGrace) continue;
                var pending = session.Copy();
                pending.IsLive = false;
                next.Sessions[session.Id] = pending;
            }
            return next;
        }

        static Session Reconcile(Session existing, RegistryEntry entry, DateTime now)
        {
            var at = entry.StatusUpdatedAt ?? now;
            var session = existing != null ? existing.Copy() : new Session
            {
                Id = entry.SessionId, Phase = entry.Phase ?? Phase.Idle, UpdatedAt = at, PhaseChangedAt = at,
            };
            session.Name = entry.Name ?? session.Name;
            session.StartedAt = entry.StartedAt ?? session.StartedAt;
            session.IsLive = true;
            if (session.Cwd == "") session.Cwd = entry.Cwd;

            // Registry status wins only when it is newer than our last hook event, and only for transitions
            // hooks can miss (Esc interrupts emit no Stop; sessions without hooks).
            if (entry.Phase == null || entry.StatusUpdatedAt == null) return session;
            if (session.HasHookData && entry.StatusUpdatedAt <= session.UpdatedAt) return session;
            // Idle with no newer hook means nothing is running: subagents killed by an Esc interrupt never
            // send SubagentStop, and a stale count would read as "busy" forever.
            if (entry.Phase == Phase.Idle) session.Subagents = new string[0];
            if (session.Phase == Phase.Working && entry.Phase == Phase.Idle)
            {
                session = session.To(Phase.Idle, at);
                session.Activity = null;
            }
            else if (entry.Phase == Phase.Working && (session.Phase == Phase.Idle || session.Phase == Phase.Done))
                session = session.To(Phase.Working, at);
            return session;
        }

        /// Live sessions, the one the collapsed pill represents first.
        public static List<Session> Visible(State state)
        {
            var order = new[] { Phase.Waiting, Phase.Working, Phase.Done, Phase.Idle };
            return state.Sessions.Values.Where(s => s.IsLive)
                .OrderBy(s => Array.IndexOf(order, s.Phase)).ThenByDescending(s => s.UpdatedAt).ToList();
        }
    }

    // MARK: Focus

    public sealed class UsageSample
    {
        public double Percent;
        public DateTime At;
    }

    /// A stretch of time where keeping Claude busy is the user's main job. Tracks how much of it
    /// Claude spent working versus waiting on the user, and when to nudge the user back.
    public sealed class Focus
    {
        /// Longer gaps between ticks (sleep, a stalled main thread) are not counted as time.
        public const double MaxTickGap = 5;

        public DateTime StartedAt;
        public DateTime? EndedAt;
        /// 5-hour usage when the focus started; the forecast measures the focus's own pace from it.
        public UsageSample Baseline;
        public double BusySeconds, IdleSeconds;
        public int TurnsCompleted, NudgeCount, HandoffCount;
        public TimeSpan TotalHandoff;
        /// Since when Claude has been waiting on the user (null while Claude is busy).
        public DateTime? NeedsYouSince;
        DateTime? lastSignalAt;
        DateTime lastTickAt;
        Dictionary<string, Phase> lastPhases = new Dictionary<string, Phase>();

        public Focus(DateTime now, Usage usage)
        {
            StartedAt = lastTickAt = now;
            if (usage != null && usage.FiveHour != null) Baseline = new UsageSample { Percent = usage.FiveHour.Used, At = now };
        }

        public double? BusyShare
        {
            get { var total = BusySeconds + IdleSeconds; return total > 0 ? BusySeconds / total : (double?)null; }
        }

        public TimeSpan? AverageHandoff
        {
            get { return HandoffCount > 0 ? TimeSpan.FromTicks(TotalHandoff.Ticks / HandoffCount) : (TimeSpan?)null; }
        }

        public TimeSpan Duration(DateTime now) { return (EndedAt ?? now) - StartedAt; }

        /// Claude is waiting on the user: a session finished or asked something, or nothing is busy.
        /// An idle session next to a busy one is ignored, so a parked terminal does not nag.
        public static bool NeedsYou(IList<Session> sessions)
        {
            return sessions.Any(s => !s.IsBusy && (s.Phase == Phase.Done || s.Phase == Phase.Waiting)) || !sessions.Any(s => s.IsBusy);
        }

        /// Advances to `now`; true when the user should be reminded.
        public bool Tick(IList<Session> sessions, DateTime now, double nudgeSeconds)
        {
            var elapsed = Math.Min(Math.Max((now - lastTickAt).TotalSeconds, 0), MaxTickGap);
            if (sessions.Any(s => s.IsBusy)) BusySeconds += elapsed; else IdleSeconds += elapsed;
            Phase before;
            TurnsCompleted += sessions.Count(s => s.Phase == Phase.Done && lastPhases.TryGetValue(s.Id, out before) && before == Phase.Working);
            lastPhases = sessions.ToDictionary(s => s.Id, s => s.Phase);
            lastTickAt = now;

            if (!NeedsYou(sessions))
            {
                if (NeedsYouSince != null) { HandoffCount++; TotalHandoff += now - NeedsYouSince.Value; }
                NeedsYouSince = lastSignalAt = null;
                return false;
            }
            // The phase-change flash is the first signal; reminders follow every interval after it.
            NeedsYouSince = NeedsYouSince ?? now;
            lastSignalAt = lastSignalAt ?? now;
            if ((now - lastSignalAt.Value).TotalSeconds < nudgeSeconds) return false;
            lastSignalAt = now;
            NudgeCount++;
            return true;
        }
    }

    // MARK: Forecast

    public enum Projection { Unknown, HitsLimit, StaysUnder, AtLimit }

    /// Straight-line projection of a usage window: "at the pace so far, when do I hit 100%?"
    public sealed class Forecast
    {
        public static readonly TimeSpan FiveHours = TimeSpan.FromHours(5), Week = TimeSpan.FromDays(7);
        /// Below this much observed time a rate is mostly noise.
        const double MinimumSpan = 5 * 60;

        public Projection Projection;
        public DateTime LimitAt;
        public double PercentAtReset;
        /// Pace measured since the current focus started, rather than since the window opened.
        public bool AtFocusPace;

        /// Uses the focus baseline when it lies inside the current window and is old enough;
        /// otherwise the window's average pace (usage counted from zero at window start).
        public static Forecast Project(UsageWindow window, TimeSpan length, UsageSample baseline, DateTime now)
        {
            if (window == null) return null;
            if (window.ResetsAt == null) return new Forecast();
            var start = window.ResetsAt.Value - length;
            if (baseline != null && baseline.At >= start && (now - baseline.At).TotalSeconds >= MinimumSpan)
            {
                var rate = Math.Max(window.Used - baseline.Percent, 0) / (now - baseline.At).TotalSeconds;
                var forecast = AtRate(window, rate, now);
                forecast.AtFocusPace = true;
                return forecast;
            }
            var elapsed = (now - start).TotalSeconds;
            if (elapsed < MinimumSpan && window.Used < 100) return new Forecast();
            return AtRate(window, window.Used / Math.Max(elapsed, 1), now);
        }

        static Forecast AtRate(UsageWindow window, double rate, DateTime now)
        {
            if (window.Used >= 100) return new Forecast { Projection = Projection.AtLimit };
            var untilReset = Math.Max((window.ResetsAt.Value - now).TotalSeconds, 0);
            if (rate > 0 && (100 - window.Used) / rate < untilReset)
                return new Forecast { Projection = Projection.HitsLimit, LimitAt = now.AddSeconds((100 - window.Used) / rate) };
            return new Forecast { Projection = Projection.StaysUnder, PercentAtReset = window.Used + rate * untilReset };
        }
    }

    // MARK: Claude Code settings

    /// Adds/removes our hooks and statusline in a Claude Code settings dictionary; returns a new one.
    public static class SettingsInstaller
    {
        public const string Marker = "seshicator-hook";
        public static readonly string[] Events =
        {
            "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd", "SubagentStart", "SubagentStop",
        };

        public static JsonObject Install(JsonObject settings, string hookBinary)
        {
            var next = Uninstall(settings);
            var hooks = new JsonObject(Json.Obj(next, "hooks") ?? new JsonObject());
            foreach (var name in Events)
            {
                var group = new JsonObject();
                if (name == "PreToolUse" || name == "PostToolUse") group["matcher"] = "*";
                // With `args` Claude Code starts the exe itself; otherwise every event would launch Git Bash first.
                group["hooks"] = new object[]
                {
                    new JsonObject { { "type", "command" }, { "command", hookBinary }, { "args", new object[] { "event" } }, { "timeout", 5 } },
                };
                hooks[name] = (Json.List(hooks, name) ?? new object[0]).Concat(new object[] { group }).ToArray();
            }
            next["hooks"] = hooks;
            if (!next.ContainsKey("statusLine"))
            {
                // The statusline always goes through a shell, where Git Bash would eat backslashes.
                var path = hookBinary.Replace('\\', '/');
                if (path.Contains(" ")) path = "\"" + path + "\"";
                next["statusLine"] = new JsonObject { { "type", "command" }, { "command", path + " statusline" }, { "padding", 0 } };
            }
            return next;
        }

        public static bool OwnsStatusline(JsonObject settings) { return IsOurs(Json.Obj(settings, "statusLine")); }

        public static JsonObject Uninstall(JsonObject settings)
        {
            var next = new JsonObject(settings);
            var hooks = Json.Obj(settings, "hooks");
            if (hooks != null)
            {
                var cleaned = new JsonObject();
                foreach (var pair in hooks)
                {
                    var groups = pair.Value as object[];
                    var kept = groups == null ? null : groups.Select(WithoutOurs).Where(g => g != null).ToArray();
                    if (kept == null) cleaned[pair.Key] = pair.Value;
                    else if (kept.Length > 0) cleaned[pair.Key] = kept;
                }
                if (cleaned.Count > 0) next["hooks"] = cleaned; else next.Remove("hooks");
            }
            if (OwnsStatusline(settings)) next.Remove("statusLine");
            return next;
        }

        static object WithoutOurs(object value)
        {
            var group = value as JsonObject;
            var entries = Json.List(group, "hooks");
            if (entries == null) return value;
            var kept = entries.Where(e => !IsOurs(e as JsonObject)).ToArray();
            if (kept.Length == 0) return null;
            var next = new JsonObject(group);
            next["hooks"] = kept;
            return next;
        }

        static bool IsOurs(JsonObject entry) { return (Json.Str(entry, "command") ?? "").Contains(Marker); }
    }

    // MARK: Fullscreen

    /// One visible app window, in screen pixels.
    public sealed class WindowInfo
    {
        public int Left, Top, Right, Bottom;
        public bool HasTitleBar;
    }

    public static class FullscreenDetector
    {
        /// Whether the window under the island (top centre of `screen`) is fullscreen. `windows` run front to back,
        /// so a fullscreen app hidden behind a normal window there doesn't count.
        public static bool IsCovered(WindowInfo screen, IEnumerable<WindowInfo> windows)
        {
            var x = (screen.Left + screen.Right) / 2;
            var under = windows.FirstOrDefault(w => w.Left <= x && x < w.Right && w.Top <= screen.Top && screen.Top < w.Bottom);
            if (under == null || under.Left > screen.Left || under.Top > screen.Top || under.Right < screen.Right || under.Bottom < screen.Bottom) return false;
            // With an auto-hiding taskbar a maximized window covers the screen too, but it keeps its title bar and hangs over the edges.
            return !under.HasTitleBar
                || (under.Left == screen.Left && under.Top == screen.Top && under.Right == screen.Right && under.Bottom == screen.Bottom);
        }
    }

    // MARK: Paths

    public static class Paths
    {
        public static readonly string Home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        public static readonly string Data = Path.Combine(Home, ".seshicator");
        public static readonly string UsageCache = Path.Combine(Data, "usage.json");
        public static readonly string Debug = Path.Combine(Data, "debug");
        public static readonly string ClaudeSettings = Path.Combine(Home, ".claude", "settings.json");
        public static readonly string ClaudeSessions = Path.Combine(Home, ".claude", "sessions");
        public static readonly string Pipe = "seshicator-" + Environment.UserName;

        /// Replaces the file in one step, so a reader never sees half of it.
        public static void WriteAtomic(string path, string text)
        {
            var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            File.WriteAllText(temp, text);
            try
            {
                if (File.Exists(path)) File.Replace(temp, path, null); else File.Move(temp, path);
            }
            catch
            {
                File.Delete(temp);
                throw;
            }
        }
    }
}
