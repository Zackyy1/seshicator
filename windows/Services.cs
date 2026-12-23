// State holders and I/O: session store, registry scan, pipe server, focus timer, preferences, startup entry.
// Everything except PipeServer's thread runs on the UI thread.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Media;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Seshicator
{
    public enum FlashKind { Done, Attention, Nudge }

    static class Log
    {
        /// Keeps only the latest message; the app has no console.
        public static void Write(string message)
        {
            Trace.WriteLine("Seshicator: " + message);
            try
            {
                Directory.CreateDirectory(Paths.Debug);
                File.WriteAllText(Path.Combine(Paths.Debug, "last-error.txt"), DateTime.Now + " " + message);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }

    sealed class SessionStore
    {
        State state;
        readonly RegistryScanner scanner = new RegistryScanner();
        DispatcherTimer timer;

        public event Action Changed = delegate { };
        public event Action<FlashKind> Flashed = delegate { };
        public List<Session> Sessions { get; private set; }

        public SessionStore(State state) { Set(state); }

        public Session Primary { get { return Sessions.FirstOrDefault(); } }
        public Usage Usage { get { return state.Usage; } }
        /// Subagents running right now across all visible sessions.
        public int SubagentCount { get { return Sessions.Sum(s => s.Subagents.Length); } }

        void Set(State next)
        {
            state = next;
            Sessions = Reducer.Visible(next);
            Changed();
        }

        public void Start()
        {
            timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1.5) };
            timer.Tick += (s, e) => RefreshRegistry();
            timer.Start();
            RefreshRegistry();
        }

        void RefreshRegistry() { Set(Reducer.Merge(scanner.Scan(), state, DateTime.UtcNow)); }

        public void Receive(string message)
        {
            var json = Json.Parse(message);
            var hook = HookEvent.FromJson(Json.Obj(json, "hook"));
            var usage = Usage.Parse(Json.Obj(json, "usage"), DateTime.UtcNow);
            if (hook != null)
            {
                var before = state.Find(hook.SessionId);
                Set(Reducer.Apply(hook, state));
                var after = state.Find(hook.SessionId);
                if (after == null || (before != null && before.Phase == after.Phase)) return;
                if (after.Phase == Phase.Done) Flashed(FlashKind.Done);
                if (after.Phase == Phase.Waiting) Flashed(FlashKind.Attention);
            }
            else if (usage != null)
            {
                Set(Reducer.Apply(usage, state));
                try { Paths.WriteAtomic(Paths.UsageCache, Json.Write(state.Usage.ToJson())); }
                catch (IOException e) { Log.Write("could not cache usage: " + e.Message); }
                catch (UnauthorizedAccessException e) { Log.Write("could not cache usage: " + e.Message); }
            }
            else Log.Write("dropped undecodable message (" + message.Length + " chars)");
        }

        public static Usage LoadCachedUsage()
        {
            try { return Usage.Parse(Json.Parse(File.ReadAllText(Paths.UsageCache)), DateTime.UtcNow); }
            catch (IOException) { return null; }
            catch (UnauthorizedAccessException) { return null; }
        }
    }

    /// Reads Claude Code's live-session registry (`~/.claude/sessions/*.json`).
    sealed class RegistryScanner
    {
        /// Last good parse per file, so catching Claude mid-write doesn't make a session blink out.
        Dictionary<string, RegistryEntry> known = new Dictionary<string, RegistryEntry>();

        public List<RegistryEntry> Scan()
        {
            var next = new Dictionary<string, RegistryEntry>();
            try
            {
                foreach (var file in Directory.GetFiles(Paths.ClaudeSessions, "*.json"))
                {
                    var entry = Read(file);
                    if (entry != null || known.TryGetValue(file, out entry)) next[file] = entry;
                }
            }
            catch (DirectoryNotFoundException) { }
            catch (IOException) { next = known; }
            catch (UnauthorizedAccessException) { next = known; }
            known = next;
            return known.Values.Where(e => e.IsInteractive && IsAlive(e)).ToList();
        }

        static RegistryEntry Read(string file)
        {
            try
            {
                using (var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var reader = new StreamReader(stream)) return RegistryEntry.Parse(reader.ReadToEnd());
            }
            catch (IOException) { return null; }
            catch (UnauthorizedAccessException) { return null; }
        }

        /// The file outlives a crashed session or closed terminal, and Windows soon gives its PID to
        /// another program, so the start time has to match as well.
        static bool IsAlive(RegistryEntry entry)
        {
            try
            {
                using (var process = Process.GetProcessById(entry.Pid))
                    return entry.ProcStart == null
                        || Math.Abs(process.StartTime.ToFileTimeUtc() - entry.ProcStart.Value) < 2 * TimeSpan.TicksPerSecond;
            }
            catch (ArgumentException) { return false; }
            catch (InvalidOperationException) { return false; }
            // Exists but belongs to someone else (elevated terminal): the start time can't be read.
            catch (System.ComponentModel.Win32Exception) { return true; }
        }
    }

    /// Accepts one-shot connections from seshicator-hook, one at a time and in order.
    static class PipeServer
    {
        const int MaxMessageBytes = 256 * 1024;
        static readonly TimeSpan ReadTimeout = TimeSpan.FromSeconds(1);

        public static void Start(Action<string> onMessage)
        {
            new Thread(() => Run(onMessage)) { IsBackground = true, Name = "pipe" }.Start();
        }

        static NamedPipeServerStream Open()
        {
            return new NamedPipeServerStream(Paths.Pipe, PipeDirection.In, 4, PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
        }

        static void Run(Action<string> onMessage)
        {
            NamedPipeServerStream next = null;
            while (true)
            {
                try
                {
                    using (var pipe = next ?? Open())
                    {
                        next = null;
                        pipe.WaitForConnection();
                        // Opened before reading, so there is always an instance for the next hook to find.
                        next = Open();
                        onMessage(ReadAll(pipe));
                    }
                }
                catch (Exception e)
                {
                    // Still useful without live hooks: the registry poll keeps running/idle state.
                    Log.Write("pipe: " + e.Message);
                    Thread.Sleep(1000);
                }
            }
        }

        static string ReadAll(Stream pipe)
        {
            var deadline = DateTime.UtcNow + ReadTimeout;
            var data = new MemoryStream();
            var buffer = new byte[16 * 1024];
            while (data.Length < MaxMessageBytes)
            {
                var read = pipe.ReadAsync(buffer, 0, buffer.Length);
                var left = deadline - DateTime.UtcNow;
                if (left <= TimeSpan.Zero || !read.Wait(left)) throw new TimeoutException("client stalled");
                if (read.Result == 0) break;
                data.Write(buffer, 0, read.Result);
            }
            return Encoding.UTF8.GetString(data.ToArray());
        }
    }

    /// Finds out whether another app is fullscreen on the island's screen (a video, a game, a presentation).
    static class FullscreenMonitor
    {
        public static bool IsActive()
        {
            var bounds = System.Windows.Forms.Screen.PrimaryScreen.Bounds;
            return FullscreenDetector.IsCovered(new WindowInfo { Left = bounds.Left, Top = bounds.Top, Right = bounds.Right, Bottom = bounds.Bottom }, AppWindows());
        }

        /// Front to back. Leaves out the desktop, minimized windows, ones on other virtual desktops, and
        /// overlays (graphics drivers, screen recorders, this island), which often span the whole screen unseen.
        static List<WindowInfo> AppWindows()
        {
            var windows = new List<WindowInfo>();
            EnumWindows((window, _) =>
            {
                NativeRect rect;
                int cloaked;
                if (!IsWindowVisible(window) || IsIconic(window) || (GetWindowLong(window, ExStyle) & Overlay) != 0) return true;
                if (DwmGetWindowAttribute(window, Cloaked, out cloaked, sizeof(int)) == 0 && cloaked != 0) return true;
                var name = new StringBuilder(64);
                GetClassName(window, name, name.Capacity);
                if (name.ToString() == "Progman" || name.ToString() == "WorkerW" || !GetWindowRect(window, out rect)) return true;
                windows.Add(new WindowInfo
                {
                    Left = rect.Left, Top = rect.Top, Right = rect.Right, Bottom = rect.Bottom,
                    HasTitleBar = (GetWindowLong(window, Style) & Caption) == Caption,
                });
                return true;
            }, IntPtr.Zero);
            return windows;
        }

        const int Style = -16, ExStyle = -20, Caption = 0x00C00000, Cloaked = 14;
        /// Click-through, tool window, or never activated.
        const int Overlay = 0x20 | 0x80 | 0x08000000;

        delegate bool EnumProc(IntPtr window, IntPtr parameter);
        [StructLayout(LayoutKind.Sequential)] struct NativeRect { public int Left, Top, Right, Bottom; }
        [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc callback, IntPtr parameter);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr window);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out NativeRect rect);
        [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr window, int index);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int size);
        [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int size);
    }

    /// Runs the user's focus: ticks once a second while active, nudges (visual + optional sound)
    /// whenever Claude has been waiting on the user for a full interval.
    sealed class FocusStore
    {
        readonly SessionStore sessions;
        readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };

        public event Action Changed = delegate { };
        public event Action Nudged = delegate { };
        public Focus Current { get; private set; }
        /// The most recently ended focus, kept for the summary in the expanded panel.
        public Focus LastEnded { get; private set; }
        public bool IsActive { get { return Current != null; } }

        public FocusStore(SessionStore sessions, Focus current = null)
        {
            this.sessions = sessions;
            Current = current;
            timer.Tick += (s, e) =>
            {
                if (!Current.Tick(sessions.Sessions, DateTime.UtcNow, Preferences.NudgeSeconds)) return;
                Nudged();
                if (Preferences.SoundEnabled) Preferences.Play(Preferences.Sound);
            };
        }

        public void Start()
        {
            if (Current != null) return;
            Current = new Focus(DateTime.UtcNow, sessions.Usage);
            timer.Start();
            Changed();
        }

        public void Stop()
        {
            timer.Stop();
            if (Current == null) return;
            Current.EndedAt = DateTime.UtcNow;
            LastEnded = Current;
            Current = null;
            Changed();
        }
    }

    /// User preferences, kept in HKCU\Software\Seshicator.
    static class Preferences
    {
        const string Root = @"HKEY_CURRENT_USER\Software\Seshicator";
        public static readonly int[] IntervalChoices = { 30, 60, 120, 180, 300, 600 };
        /// Files in C:\Windows\Media; the Mac's sounds don't exist here.
        public static readonly string[] SoundChoices =
        {
            "Windows Notify System Generic", "Windows Notify Calendar", "Windows Notify Email", "Windows Notify Messaging", "chimes", "ding", "tada",
        };

        public static int NudgeSeconds
        {
            get { var stored = Registry.GetValue(Root, "NudgeSeconds", null) as int?; return stored != null && IntervalChoices.Contains(stored.Value) ? stored.Value : 60; }
            set { Registry.SetValue(Root, "NudgeSeconds", value); }
        }

        public static bool SoundEnabled
        {
            get { return (Registry.GetValue(Root, "SoundEnabled", null) as int? ?? 1) != 0; }
            set { Registry.SetValue(Root, "SoundEnabled", value ? 1 : 0); }
        }

        public static string Sound
        {
            get { var stored = Registry.GetValue(Root, "Sound", null) as string; return SoundChoices.Contains(stored) ? stored : "Windows Notify Messaging"; }
            set { Registry.SetValue(Root, "Sound", value); }
        }

        public static bool LaunchConfigured
        {
            get { return Registry.GetValue(Root, "LaunchConfigured", null) != null; }
            set { Registry.SetValue(Root, "LaunchConfigured", 1); }
        }

        public static void Play(string name)
        {
            var path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Media", name + ".wav");
            if (File.Exists(path)) new SoundPlayer(path).Play(); else Log.Write("system sound " + name + " not found");
        }
    }

    /// The per-user Run entry in the registry.
    static class LaunchAtLogin
    {
        const string Name = "Seshicator";
        const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
        const string Approved = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";

        /// First launch: turn it on by default. Afterwards the user's choice is left alone.
        public static void EnableOnFirstLaunch()
        {
            if (Preferences.LaunchConfigured) return;
            Preferences.LaunchConfigured = true;
            IsEnabled = true;
        }

        public static bool IsEnabled
        {
            get { using (var key = Registry.CurrentUser.OpenSubKey(Run)) return key != null && key.GetValue(Name) != null; }
            set
            {
                using (var key = Registry.CurrentUser.CreateSubKey(Run))
                    if (value) key.SetValue(Name, "\"" + System.Reflection.Assembly.GetExecutingAssembly().Location + "\"");
                    else key.DeleteValue(Name, false);
            }
        }

        /// Switched off in Windows' own Startup Apps list, which overrides the Run entry (odd first byte = off).
        public static bool IsBlocked
        {
            get { var flag = Registry.GetValue(Approved, Name, null) as byte[]; return IsEnabled && flag != null && flag.Length > 0 && (flag[0] & 1) == 1; }
        }
    }
}
