// The island itself: outline, springy resizing, flashes, and the always-on-top window that hosts it.
using System;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Seshicator
{
    enum Mode { Collapsed, Hover, Expanded }

    static class Layout
    {
        /// PCs have no camera housing, so the island draws one the size of a MacBook's.
        public const double NotchWidth = 185, NotchHeight = 32;
        public const double GlyphSize = 12, GlyphInset = 8, CollapsedDrop = 1, EarRadius = 8, SlotWidth = GlyphSize + GlyphInset;
        public const double WingWidth = 165, HoverWidth = NotchWidth + 2 * WingWidth + 40, ExpandedWidth = 640;
        public const double HoverMaxHeight = 200, ExpandedMaxHeight = 720;
        /// Room below and beside the largest island for strokes.
        public const double Margin = 28;
        public const double WindowWidth = ExpandedWidth + 2 * Margin, WindowHeight = NotchHeight + ExpandedMaxHeight + Margin;

        public static double CollapsedWidth(bool sideSlots)
        {
            return NotchWidth + 2 * (EarRadius + GlyphSize + 2 * GlyphInset + (sideSlots ? SlotWidth : 0));
        }

        public static double Radius(Mode mode) { return mode == Mode.Collapsed ? 12 : mode == Mode.Hover ? 22 : 28; }
    }

    sealed class Island : Grid
    {
        readonly SessionStore store;
        readonly FocusStore focus;
        readonly Views views;
        readonly bool animated;
        readonly Path surface = new Path(), edge = Outline(1), waiting = Outline(1), flash = Outline(1.5), nudge = Outline(2.5);
        readonly GradientStop edgeTop = new GradientStop(Theme.Fade(Theme.Edge, 0), 0), edgeBottom = new GradientStop(Theme.Edge, 1);
        readonly GradientStop blackUntil = new GradientStop(Colors.Black, 0);
        readonly Grid contents = new Grid();
        readonly Spring width = new Spring(), height = new Spring(), radius = new Spring();
        FrameworkElement content;
        Live live;
        TimeSpan lastFrame;
        bool moving;

        public Mode Mode { get; private set; }
        public bool Shown { get { return !hidden && (store.Primary != null || focus.IsActive); } }

        /// Out of the way of a fullscreen app.
        public bool Hidden { set { if (hidden == value) return; hidden = value; Refresh(); } }
        bool hidden;

        /// The island's target rectangle within this element, for hover hit-testing.
        public Rect Target { get { return new Rect((Layout.WindowWidth - width.Target) / 2, 0, width.Target, height.Target); } }

        public Island(SessionStore store, FocusStore focus, Action quit, Mode mode = Mode.Collapsed, bool animated = true)
        {
            this.store = store;
            this.focus = focus;
            this.animated = animated;
            views = new Views(store, focus, () => SetMode(Mode.Expanded), quit);
            Width = Layout.WindowWidth;
            Height = Layout.WindowHeight;
            Opacity = 0;
            TextOptions.SetTextFormattingMode(this, TextFormattingMode.Ideal);
            TextOptions.SetTextRenderingMode(this, TextRenderingMode.Grayscale);

            surface.Fill = new LinearGradientBrush(new GradientStopCollection { blackUntil, new GradientStop(Theme.SurfaceBottom, 1) }, 90);
            edge.Stroke = new LinearGradientBrush(new GradientStopCollection { edgeTop, edgeBottom }, 90);
            waiting.Stroke = Theme.Solid(Theme.Fade(Theme.WaitingColor, 0.6));
            nudge.Stroke = Theme.Claude;
            flash.Opacity = nudge.Opacity = 0;

            // Canvases, so the per-frame outline changes never trigger layout.
            var back = new Canvas();
            back.Children.Add(surface);
            var front = new Canvas { IsHitTestVisible = false };
            foreach (var path in new[] { edge, waiting, flash, nudge }) front.Children.Add(path);
            contents.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            Children.Add(back);
            Children.Add(contents);
            Children.Add(front);

            MouseLeftButtonUp += (s, e) => SetMode(Mode == Mode.Expanded ? Mode.Hover : Mode.Expanded);
            store.Changed += Refresh;
            store.Flashed += Flash;
            focus.Changed += Refresh;
            focus.Nudged += () => Flash(FlashKind.Nudge);

            Mode = mode;
            Swap();
            Refresh();
            foreach (var spring in new[] { width, height, radius }) spring.Snap();
            Draw();
        }

        static Path Outline(double thickness) { return new Path { StrokeThickness = thickness }; }

        // MARK: State

        /// Brings everything in line with the stores; also run once a second for the clocks.
        public void Refresh()
        {
            var shown = Shown;
            if (!shown && Mode != Mode.Collapsed) { SetMode(Mode.Collapsed); return; }
            live.Refresh();
            waiting.Visibility = store.Primary != null && store.Primary.Phase == Phase.Waiting ? Visibility.Visible : Visibility.Hidden;
            var opacity = shown ? 1.0 : 0.0;
            if ((Tag as double?) != opacity)
            {
                Tag = opacity;
                if (animated) BeginAnimation(OpacityProperty, Ui.Ease(opacity, 0.3)); else Opacity = opacity;
            }
            var edgeColor = focus.IsActive ? Theme.FocusEdge : Theme.Edge;
            if ((edge.Tag as Color?) != edgeColor)
            {
                edge.Tag = edgeColor;
                Tint(edgeTop, Theme.Fade(edgeColor, 0));
                Tint(edgeBottom, edgeColor);
            }
            Retarget();
        }

        void Tint(GradientStop stop, Color color)
        {
            if (animated) stop.BeginAnimation(GradientStop.ColorProperty, new ColorAnimation(color, TimeSpan.FromSeconds(0.5))); else stop.Color = color;
        }

        public void SetMode(Mode mode)
        {
            if (mode == Mode) return;
            Mode = mode;
            Swap();
            Refresh();
        }

        /// Cross-fades to the content of the current mode; the new detail slides down 8pt into place.
        void Swap()
        {
            var old = content;
            if (old != null)
            {
                old.IsHitTestVisible = false;
                var fade = Ui.Ease(0, 0.15);
                fade.Completed += (s, e) => contents.Children.Remove(old);
                old.BeginAnimation(OpacityProperty, fade);
            }

            var mode = Mode;
            FrameworkElement detail = null;
            live = new Live(() => "", () =>
            {
                if (mode == Mode.Collapsed) return views.CompactRow();
                detail = mode == Mode.Hover ? views.Hover() : views.Expanded();
                var stack = new StackPanel();
                stack.Children.Add(views.WideRow());
                stack.Children.Add(detail);
                return stack;
            });
            content = new Border { Child = live, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top };
            if (mode != Mode.Collapsed) content.Width = mode == Mode.Hover ? Layout.HoverWidth : Layout.ExpandedWidth;
            var current = content;
            content.SizeChanged += (s, e) => { if (current == content) Retarget(); };
            contents.Children.Add(content);
            if (old == null) return;

            content.Opacity = 0;
            content.BeginAnimation(OpacityProperty, Ui.Ease(1, 0.25));
            if (detail == null) return;
            var slide = new TranslateTransform(0, -8);
            detail.RenderTransform = slide;
            slide.BeginAnimation(TranslateTransform.YProperty, Ui.Ease(0, 0.35));
        }

        // MARK: Size

        void Retarget()
        {
            if (!Shown) { width.Target = Layout.NotchWidth; height.Target = Layout.NotchHeight; }
            else if (Mode == Mode.Collapsed)
            {
                width.Target = Layout.CollapsedWidth(store.SubagentCount > 0);
                height.Target = Layout.NotchHeight + Layout.CollapsedDrop;
            }
            else
            {
                content.Measure(new Size(content.Width, double.PositiveInfinity));
                width.Target = content.Width;
                height.Target = Math.Min(Math.Ceiling(content.DesiredSize.Height), Layout.NotchHeight + (Mode == Mode.Hover ? Layout.HoverMaxHeight : Layout.ExpandedMaxHeight));
            }
            radius.Target = Layout.Radius(Mode);
            if (!animated || moving || (width.Settled && height.Settled && radius.Settled)) return;
            moving = true;
            lastFrame = TimeSpan.Zero;
            CompositionTarget.Rendering += Frame;
        }

        void Frame(object sender, EventArgs e)
        {
            var now = ((RenderingEventArgs)e).RenderingTime;
            if (now == lastFrame) return;
            var elapsed = lastFrame == TimeSpan.Zero ? 1 / 60.0 : Math.Min((now - lastFrame).TotalSeconds, 0.05);
            lastFrame = now;
            var settled = new[] { width, height, radius }.Count(spring => spring.Advance(elapsed)) == 3;
            Draw();
            if (!settled) return;
            moving = false;
            CompositionTarget.Rendering -= Frame;
        }

        /// Flat top that flares into the screen edge with concave "ears", rounded bottom corners.
        void Draw()
        {
            double w = width.Value, h = height.Value, ear = Math.Min(Layout.EarRadius, w / 4), x = (Layout.WindowWidth - w) / 2;
            var r = Math.Min(radius.Value, Math.Min((w - 2 * ear) / 2, Math.Max(h - ear, 0)));
            var shape = new StreamGeometry();
            using (var path = shape.Open())
            {
                path.BeginFigure(new Point(x, 0), true, true);
                path.QuadraticBezierTo(new Point(x + ear, 0), new Point(x + ear, ear), true, true);
                path.LineTo(new Point(x + ear, h - r), true, true);
                path.QuadraticBezierTo(new Point(x + ear, h), new Point(x + ear + r, h), true, true);
                path.LineTo(new Point(x + w - ear - r, h), true, true);
                path.QuadraticBezierTo(new Point(x + w - ear, h), new Point(x + w - ear, h - r), true, true);
                path.LineTo(new Point(x + w - ear, ear), true, true);
                path.QuadraticBezierTo(new Point(x + w - ear, 0), new Point(x + w, 0), true, true);
            }
            shape.Freeze();
            foreach (var outline in new[] { surface, edge, waiting, flash, nudge }) outline.Data = shape;
            contents.Clip = shape;
            // Pure black where it meets the screen edge, easing into warm graphite below.
            blackUntil.Offset = Layout.NotchHeight * 0.4 / h;
        }

        // MARK: Flash

        /// One hairline pulse in the phase colour; a focus nudge pulses twice, heavier, to register from across the room.
        void Flash(FlashKind kind)
        {
            var frames = new DoubleAnimationUsingKeyFrames();
            var time = 0.0;
            Action<double, double> to = (value, seconds) => frames.KeyFrames.Add(new EasingDoubleKeyFrame(value, KeyTime.FromTimeSpan(TimeSpan.FromSeconds(time += seconds)), new SineEase { EasingMode = EasingMode.EaseInOut }));
            if (kind == FlashKind.Nudge) { to(1, 0.15); to(0.15, 0.35); to(1, 0.15); to(1, 0.5); to(0, 1.2); }
            else { to(1, 0.2); to(1, 0.4); to(0, 1.2); }
            if (kind != FlashKind.Nudge) flash.Stroke = kind == FlashKind.Done ? Theme.Ready : Theme.Waiting;
            (kind == FlashKind.Nudge ? nudge : flash).BeginAnimation(OpacityProperty, frames);
        }

        /// SwiftUI's spring(response: 0.4, dampingFraction: 0.9): keeps its speed when retargeted mid-flight.
        sealed class Spring
        {
            const double Omega = 2 * Math.PI / 0.4, Damping = 0.9, Step = 1 / 480.0;
            public double Value, Target;
            double velocity;

            public bool Settled { get { return Value == Target && velocity == 0; } }
            public void Snap() { Value = Target; velocity = 0; }

            public bool Advance(double seconds)
            {
                for (; seconds > 0; seconds -= Step)
                {
                    velocity += (Omega * Omega * (Target - Value) - 2 * Damping * Omega * velocity) * Step;
                    Value += velocity * Step;
                }
                if (Math.Abs(Target - Value) < 0.05 && Math.Abs(velocity) < 1) Snap();
                return Settled;
            }
        }
    }

    /// Transparent, never-focused window at the top centre of the main screen. Windows passes clicks
    /// through its fully transparent pixels, so only the island itself catches the mouse.
    /// While another app is fullscreen the island stays out of the way, and only peeks out
    /// (with a sound) when a session finishes, needs the user, or a focus nudges.
    sealed class IslandWindow : Window
    {
        const double HoverDelay = 0.12, CollapseDelay = 0.3, HitSlop = 4;
        /// How long the island stays out over a fullscreen app after an alert.
        const double PeekSeconds = 6;

        readonly Island island;
        IntPtr handle;
        DateTime? pendingSince;
        bool fullscreen;
        DateTime peekUntil;

        public IslandWindow(Island island, SessionStore store, FocusStore focus)
        {
            this.island = island;
            Content = island;
            Title = "Seshicator";
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            Topmost = true;
            ShowInTaskbar = false;
            ShowActivated = false;
            Width = Layout.WindowWidth;
            Height = Layout.WindowHeight;
            Left = Top = 0;

            SourceInitialized += (s, e) =>
            {
                handle = new WindowInteropHelper(this).Handle;
                SetWindowLong(handle, ExStyle, GetWindowLong(handle, ExStyle) | NoActivate | ToolWindow);
                Place();
            };
            DpiChanged += (s, e) => PlaceSoon();
            Microsoft.Win32.SystemEvents.DisplaySettingsChanged += (s, e) => PlaceSoon();

            var clock = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            clock.Tick += (s, e) => { if (island.Mode != Mode.Collapsed) island.Refresh(); };
            clock.Start();
            var mouse = new DispatcherTimer(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(40) };
            mouse.Tick += (s, e) => { HideOverFullscreen(); FollowMouse(); };
            mouse.Start();
            var screen = new DispatcherTimer { Interval = TimeSpan.FromSeconds(0.5) };
            screen.Tick += (s, e) => fullscreen = FullscreenMonitor.IsActive();
            screen.Start();
            store.Flashed += kind =>
            {
                // Nudges already play their own sound; these are silent while the island is in plain sight.
                if (fullscreen && Preferences.SoundEnabled) Preferences.Play(Preferences.Sound);
                Peek();
            };
            focus.Nudged += Peek;
        }

        void Peek()
        {
            if (!fullscreen) return;
            peekUntil = DateTime.UtcNow.AddSeconds(PeekSeconds);
            Place(); // Back on top, in case the fullscreen app is topmost as well.
        }

        /// Stays while the user is hovering it.
        void HideOverFullscreen()
        {
            island.Hidden = fullscreen && DateTime.UtcNow >= peekUntil && island.Mode == Mode.Collapsed;
        }

        void PlaceSoon() { Dispatcher.BeginInvoke(new Action(Place), DispatcherPriority.Background); }

        void Place()
        {
            var screen = System.Windows.Forms.Screen.PrimaryScreen.Bounds;
            var scale = VisualTreeHelper.GetDpi(this).DpiScaleX;
            int w = (int)Math.Round(Layout.WindowWidth * scale), h = (int)Math.Round(Layout.WindowHeight * scale);
            SetWindowPos(handle, new IntPtr(-1), screen.Left + (screen.Width - w) / 2, screen.Top, w, h, NoActivateFlag);
        }

        /// Hover opens after a short delay, leaving collapses after a longer one.
        void FollowMouse()
        {
            NativePoint mouse;
            NativeRect window;
            if (!island.Shown || !GetCursorPos(out mouse) || !GetWindowRect(handle, out window)) { pendingSince = null; return; }
            var scale = VisualTreeHelper.GetDpi(this).DpiScaleX;
            var area = island.Target;
            area.Inflate(HitSlop, HitSlop);
            var inside = area.Contains((mouse.X - window.Left) / scale, (mouse.Y - window.Top) / scale);
            var wanted = !inside ? Mode.Collapsed : island.Mode == Mode.Collapsed ? Mode.Hover : island.Mode;
            if (wanted == island.Mode) { pendingSince = null; return; }
            pendingSince = pendingSince ?? DateTime.UtcNow;
            if ((DateTime.UtcNow - pendingSince.Value).TotalSeconds < (inside ? HoverDelay : CollapseDelay)) return;
            pendingSince = null;
            island.SetMode(wanted);
        }

        const int ExStyle = -20, NoActivate = 0x08000000, ToolWindow = 0x80;
        const uint NoActivateFlag = 0x10;

        [StructLayout(LayoutKind.Sequential)] struct NativePoint { public int X, Y; }
        [StructLayout(LayoutKind.Sequential)] struct NativeRect { public int Left, Top, Right, Bottom; }
        [DllImport("user32.dll")] static extern bool GetCursorPos(out NativePoint point);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out NativeRect rect);
        [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr window, int index);
        [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr window, int index, int value);
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
    }
}
