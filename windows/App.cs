// Entry point, tray icon, settings window, and the --snapshot debug aid.
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

[assembly: AssemblyTitle("Seshicator")]
[assembly: AssemblyProduct("Seshicator")]
[assembly: AssemblyDescription("Live status of every Claude Code session at the top of your screen")]
[assembly: AssemblyVersion("0.1.1.0")]
// Without this .NET runs in 4.0 compatibility mode, which has no per-monitor DPI.
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]

namespace Seshicator
{
    static class App
    {
        [STAThread]
        static int Main(string[] args)
        {
            if (args.Length == 2 && args[0] == "--snapshot") { Snapshots.Render(args[1]); return 0; }
            if (args.Length == 1 && args[0] == "--uninstall") return Setup.Uninstall();
            if (!Setup.IsInstalledCopy) return Setup.Install();

            bool isFirst;
            using (new Mutex(true, Paths.Pipe, out isFirst))
            {
                if (isFirst) Run();
            }
            return 0;
        }

        static void Run()
        {
            Directory.CreateDirectory(Paths.Data);
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            app.DispatcherUnhandledException += (s, e) => { Log.Write(e.Exception.ToString()); e.Handled = true; };

            var store = new SessionStore(new State { Usage = SessionStore.LoadCachedUsage() });
            var focus = new FocusStore(store);
            var window = new IslandWindow(new Island(store, focus, app.Shutdown), store, focus);
            window.Show();
            PipeServer.Start(message => app.Dispatcher.BeginInvoke(new Action(() => store.Receive(message))));
            store.Start();
            LaunchAtLogin.EnableOnFirstLaunch();
            using (var tray = new Tray(app.Shutdown)) app.Run();
        }
    }

    /// Notification-area icon with Settings… and Quit.
    sealed class Tray : IDisposable
    {
        readonly Forms.NotifyIcon icon = new Forms.NotifyIcon { Text = "Seshicator", Visible = true };
        SettingsWindow settings;

        public Tray(Action quit)
        {
            icon.ContextMenuStrip = new Forms.ContextMenuStrip { ShowImageMargin = false };
            icon.ContextMenuStrip.Items.Add("Settings…", null, (s, e) => ShowSettings());
            icon.ContextMenuStrip.Items.Add(new Forms.ToolStripSeparator());
            icon.ContextMenuStrip.Items.Add("Quit Seshicator", null, (s, e) => quit());
            icon.MouseClick += (s, e) => { if (e.Button == Forms.MouseButtons.Left) ShowSettings(); };
            Microsoft.Win32.SystemEvents.UserPreferenceChanged += (s, e) => Draw();
            Draw();
        }

        void ShowSettings()
        {
            if (settings == null)
            {
                settings = new SettingsWindow();
                settings.Closed += (s, e) => settings = null;
            }
            settings.Show();
            settings.Activate();
        }

        /// A screen with its top third filled, in the taskbar's own text colour.
        void Draw()
        {
            var light = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme", 0) as int? == 1;
            using (var bitmap = new Drawing.Bitmap(32, 32))
            using (var canvas = Drawing.Graphics.FromImage(bitmap))
            using (var brush = new Drawing.SolidBrush(light ? Drawing.Color.Black : Drawing.Color.White))
            using (var pen = new Drawing.Pen(brush, 3) { LineJoin = Drawing.Drawing2D.LineJoin.Round })
            {
                canvas.SmoothingMode = Drawing.Drawing2D.SmoothingMode.AntiAlias;
                canvas.DrawRectangle(pen, 3, 6, 26, 20);
                canvas.FillRectangle(brush, 6, 9, 20, 6);
                var handle = bitmap.GetHicon();
                var old = icon.Icon;
                using (var borrowed = Drawing.Icon.FromHandle(handle)) icon.Icon = (Drawing.Icon)borrowed.Clone();
                if (old != null) old.Dispose();
                DestroyIcon(handle);
            }
        }

        [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr icon);

        public void Dispose() { icon.Dispose(); }
    }

    sealed class SettingsWindow : Window
    {
        public SettingsWindow()
        {
            Title = "Seshicator Settings";
            SizeToContent = SizeToContent.WidthAndHeight;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            FontFamily = Theme.Sans;
            FontSize = 13;

            var sound = Choice(Preferences.SoundChoices, name => name.Replace("Windows Notify ", ""), Preferences.Sound, value => Preferences.Sound = value);
            var preview = new Button { Content = "Preview", Padding = new Thickness(8, 2, 8, 2), Margin = new Thickness(8, 0, 0, 0) };
            preview.Click += (s, e) => Preferences.Play(Preferences.Sound);
            var soundControls = new StackPanel { Orientation = Orientation.Horizontal };
            soundControls.Children.Add(sound);
            soundControls.Children.Add(preview);
            var soundRow = Row("Sound", soundControls);
            Action showSound = () => soundRow.Visibility = Preferences.SoundEnabled ? Visibility.Visible : Visibility.Collapsed;
            showSound();

            var nudgeSound = Check("Play a sound with each nudge", Preferences.SoundEnabled, value => { Preferences.SoundEnabled = value; showSound(); });
            nudgeSound.ToolTip = "Also plays when the island peeks out over a fullscreen app because Claude finished or needs you.";

            var blocked = new Button { Content = "Turned off in Windows. Open Startup Apps…", Padding = new Thickness(8, 3, 8, 3), HorizontalAlignment = HorizontalAlignment.Left };
            blocked.Click += (s, e) => Process.Start("ms-settings:startupapps");
            Action showBlocked = () => blocked.Visibility = LaunchAtLogin.IsBlocked ? Visibility.Visible : Visibility.Collapsed;
            showBlocked();
            Activated += (s, e) => showBlocked();

            var note = new TextBlock
            {
                Text = "While a focus runs, the island pulses whenever Claude has been waiting on you this long.",
                TextWrapping = TextWrapping.Wrap, FontSize = 12, Foreground = SystemColors.GrayTextBrush,
            };
            Content = new Border
            {
                Width = 340, Padding = new Thickness(20),
                Child = Ui.VStack(12,
                    new TextBlock { Text = "Focus", FontWeight = FontWeights.SemiBold },
                    Row("Nudge every", Choice(Preferences.IntervalChoices, s => s % 60 == 0 ? s / 60 + "m" : s + "s", Preferences.NudgeSeconds, value => Preferences.NudgeSeconds = value)),
                    nudgeSound,
                    soundRow, note, new Separator(),
                    Check("Launch on startup", LaunchAtLogin.IsEnabled, value => { LaunchAtLogin.IsEnabled = value; showBlocked(); }), blocked),
            };
        }

        static FrameworkElement Row(string label, FrameworkElement control)
        {
            var row = new DockPanel { LastChildFill = false };
            DockPanel.SetDock(control, Dock.Right);
            row.Children.Add(control);
            row.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center });
            System.Windows.Automation.AutomationProperties.SetName(control, label);
            return row;
        }

        static ComboBox Choice<T>(T[] values, Func<T, string> label, T selected, Action<T> save)
        {
            var box = new ComboBox { ItemsSource = values.Select(label).ToArray(), SelectedIndex = Array.IndexOf(values, selected), MinWidth = 80 };
            box.SelectionChanged += (s, e) => save(values[box.SelectedIndex]);
            return box;
        }

        static CheckBox Check(string label, bool value, Action<bool> save)
        {
            var box = new CheckBox { Content = label, IsChecked = value };
            box.Click += (s, e) => save(box.IsChecked == true);
            return box;
        }
    }

    /// Debug aid: `Seshicator.exe --snapshot <dir>` renders each island state to PNG with the Mac previews' sample data.
    static class Snapshots
    {
        public static void Render(string directory)
        {
            Directory.CreateDirectory(directory);
            Save(directory, "collapsed", Mode.Collapsed, Phase.Working, 0, false);
            Save(directory, "collapsed-waiting", Mode.Collapsed, Phase.Waiting, 0, false);
            Save(directory, "collapsed-done", Mode.Collapsed, Phase.Done, 0, false);
            Save(directory, "collapsed-idle", Mode.Collapsed, Phase.Idle, 0, false);
            Save(directory, "collapsed-subagents", Mode.Collapsed, Phase.Working, 2, false);
            Save(directory, "collapsed-focus", Mode.Collapsed, Phase.Working, 0, true);
            Save(directory, "hover", Mode.Hover, Phase.Working, 0, false);
            Save(directory, "hover-focus", Mode.Hover, Phase.Working, 2, true);
            Save(directory, "expanded", Mode.Expanded, Phase.Working, 0, false);
            Save(directory, "expanded-focus", Mode.Expanded, Phase.Working, 2, true);
        }

        static State Sample(DateTime now, Phase phase, int subagents)
        {
            Func<string, string, int, ActivityEntry> step = (text, tool, ago) => new ActivityEntry { Text = text, Tool = tool, At = now.AddSeconds(-ago) };
            var state = new State
            {
                Usage = new Usage
                {
                    UpdatedAt = now,
                    FiveHour = new UsageWindow { Used = 34, ResetsAt = now.AddSeconds(7980) },
                    SevenDay = new UsageWindow { Used = 71, ResetsAt = now.AddSeconds(356400) },
                },
            };
            state.Sessions["a"] = new Session
            {
                Id = "a", Cwd = Paths.Home + @"\Github\seshicator", Name = "Notch widget for Claude", Phase = phase, Activity = "Editing NotchRootView.swift",
                LastPrompt = "make the glow pulse twice", UpdatedAt = now, PhaseChangedAt = now.AddSeconds(-74), IsLive = true,
                Subagents = new[] { "x", "y" }.Take(subagents).ToArray(),
                History = new[] { step("Reading NotchShape.swift", "Read", 40), step("Run unit tests", "Bash", 20), step("Editing NotchRootView.swift", "Edit", 3) },
            };
            if (phase == Phase.Working)
                state.Sessions["b"] = new Session
                {
                    Id = "b", Cwd = Paths.Home + @"\Github\worthies", Name = "Web sidebar layout", Phase = Phase.Done, IsLive = true,
                    UpdatedAt = now.AddSeconds(-30), PhaseChangedAt = now.AddSeconds(-30),
                };
            return state;
        }

        static void Save(string directory, string name, Mode mode, Phase phase, int subagents, bool focused)
        {
            var now = DateTime.UtcNow;
            var store = new SessionStore(Sample(now, phase, subagents));
            Focus focus = null;
            if (focused)
            {
                focus = new Focus(now.AddSeconds(-1500), new Usage { FiveHour = new UsageWindow { Used = 22 } });
                for (var second = -1499; second <= 0; second++)
                    focus.Tick(new[] { new Session { Id = "a", Phase = second >= -300 || second % 240 < -40 ? Phase.Working : Phase.Done } }, now.AddSeconds(second), 60);
            }
            var island = new Island(store, new FocusStore(store, focus), () => { }, mode, false) { Background = new SolidColorBrush(Color.FromRgb(217, 217, 217)) };
            var size = new Size(Layout.WindowWidth, Layout.WindowHeight);
            island.Measure(size);
            island.Arrange(new Rect(size));
            island.UpdateLayout();
            var image = new RenderTargetBitmap((int)size.Width * 2, (int)size.Height * 2, 192, 192, PixelFormats.Pbgra32);
            image.Render(island);
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(image));
            using (var file = File.Create(Path.Combine(directory, name + ".png"))) png.Save(file);
        }
    }
}
