// What the island shows: theme, small drawing elements, and the collapsed / hover / expanded content.
// Port of macos/Sources/SeshicatorKit/Views; sizes and colours match it one to one.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace Seshicator
{
    static class Theme
    {
        public static readonly Color ClaudeColor = Rgb(0xD97757), Clay = Rgb(0x9A4A30), WaitingColor = Rgb(0xE8B04B), ReadyColor = Rgb(0x4CC38A),
            DangerColor = Rgb(0xE5484D), DangerDeep = Rgb(0x8F2A2E), SurfaceBottom = Rgb(0x1A1815), CardTopColor = Rgb(0x1F1D1A), CardBottom = Rgb(0x1A1816);
        static readonly Color Paper = Rgb(0xEFE9DE);
        public static readonly Color Edge = Fade(Paper, 0.14), FocusEdge = Fade(ClaudeColor, 0.45);

        public static readonly Brush Claude = Solid(ClaudeColor), ClaudeSoft = Solid(Fade(ClaudeColor, 0.88)), Waiting = Solid(WaitingColor), Ready = Solid(ReadyColor),
            Danger = Solid(DangerColor), Track = Solid(Fade(Paper, 0.08)), Rail = Solid(Fade(Paper, 0.14)), CardTop = Solid(CardTopColor),
            Primary = Solid(Paper), Secondary = Solid(Rgb(0xAAA398)), Tertiary = Solid(Rgb(0x8A847A)), OnAccent = Solid(Rgb(0x1A1210));

        public static readonly FontFamily Sans = new FontFamily("Segoe UI Variable Text, Segoe UI"), Mono = new FontFamily("Cascadia Mono, Consolas"),
            Icons = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets");

        public static Color Rgb(int hex) { return Color.FromRgb((byte)(hex >> 16), (byte)(hex >> 8), (byte)hex); }
        public static Color Fade(Color c, double opacity) { return Color.FromArgb((byte)Math.Round(255 * opacity), c.R, c.G, c.B); }
        public static Brush Solid(Color c) { var brush = new SolidColorBrush(c); brush.Freeze(); return brush; }

        public static Color Mix(Color a, Color b, double t)
        {
            return Color.FromRgb((byte)(a.R + (b.R - a.R) * t), (byte)(a.G + (b.G - a.G) * t), (byte)(a.B + (b.B - a.B) * t));
        }

        public static Brush Vertical(Color top, Color bottom) { return new LinearGradientBrush(top, bottom, 90); }

        /// Usage fill: clay → Claude orange, turning red near the limit.
        public static Color UsageFrom(double percent) { return percent >= 85 ? DangerDeep : Clay; }
        public static Color UsageTo(double percent) { return percent >= 85 ? DangerColor : ClaudeColor; }

        public static string Label(Phase phase)
        {
            return phase == Phase.Working ? "Working" : phase == Phase.Waiting ? "Needs input" : phase == Phase.Done ? "Done" : "Idle";
        }

        /// Segoe Fluent glyphs standing in for the Mac's SF Symbols.
        public static string Icon(string tool)
        {
            switch (tool)
            {
                case "Bash":
                case "PowerShell": return "\uE756";
                case "Read": return "\uE8A5";
                case "Edit":
                case "MultiEdit":
                case "Write":
                case "NotebookEdit": return "\uE70F";
                case "Grep":
                case "Glob": return "\uE721";
                case "WebFetch":
                case "WebSearch": return "\uE774";
                case "Task":
                case "Agent": return "\uE716";
                case "TodoWrite": return "\uE9D5";
                default: return (tool ?? "").StartsWith("mcp__") ? "\uEA86" : "\uE713";
            }
        }
    }

    // MARK: Building blocks

    /// A piece of view that rebuilds when its key changes and otherwise only re-runs its bindings, so
    /// ticking clocks never restart animations or swap a button out from under the mouse.
    sealed class Live : Decorator
    {
        static Live building;
        readonly Func<string> key;
        readonly Func<UIElement> build;
        readonly List<Action> bindings = new List<Action>();
        string lastKey;

        public Live(Func<string> key, Func<UIElement> build)
        {
            this.key = key;
            this.build = build;
            Bind(Refresh);
        }

        public void Refresh()
        {
            var now = key();
            if (now == lastKey)
            {
                foreach (var binding in bindings) binding();
                return;
            }
            lastKey = now;
            bindings.Clear();
            var outer = building;
            building = this;
            try { Child = build(); } finally { building = outer; }
        }

        /// Runs `apply` now and on every refresh of the Live being built.
        public static void Bind(Action apply)
        {
            apply();
            if (building != null) building.bindings.Add(apply);
        }
    }

    /// SwiftUI-style row: fixed children take their size, trimmed texts share what is left, Spacers absorb the rest.
    sealed class HStack : Panel
    {
        public sealed class Spacer : FrameworkElement { }

        readonly double spacing;

        public HStack(double spacing, params UIElement[] children)
        {
            this.spacing = spacing;
            foreach (var child in children) if (child != null) Children.Add(child);
        }

        static bool IsFlexible(UIElement child) { var text = child as TextBlock; return text != null && text.TextTrimming != TextTrimming.None; }

        double Gaps { get { return spacing * Math.Max(Children.Count - 1, 0); } }

        protected override Size MeasureOverride(Size available)
        {
            var left = available.Width - Gaps;
            double width = Gaps, height = 0;
            var flexible = Children.Cast<UIElement>().Count(IsFlexible);
            foreach (var child in Children.Cast<UIElement>().OrderBy(IsFlexible))
            {
                child.Measure(new Size(IsFlexible(child) ? Math.Max(left / flexible--, 0) : double.PositiveInfinity, double.PositiveInfinity));
                left -= child.DesiredSize.Width;
                width += child.DesiredSize.Width;
                height = Math.Max(height, child.DesiredSize.Height);
            }
            var fills = Children.OfType<Spacer>().Any() && !double.IsInfinity(available.Width);
            return new Size(fills ? available.Width : width, Math.Min(height, available.Height));
        }

        protected override Size ArrangeOverride(Size final)
        {
            var spare = Math.Max(final.Width - Gaps - Children.Cast<UIElement>().Sum(c => c.DesiredSize.Width), 0);
            double x = 0;
            foreach (UIElement child in Children)
            {
                // Segoe's lines are taller than the Mac's rows: overflow evenly rather than clip descenders.
                child.Arrange(new Rect(x, (final.Height - child.DesiredSize.Height) / 2, child.DesiredSize.Width, child.DesiredSize.Height));
                x += child.DesiredSize.Width + spacing + (child is Spacer ? spare : 0);
            }
            return final;
        }
    }

    /// Circular arc from 12 o'clock with a gradient along its length (WPF has no angular gradient, so it is drawn in short pieces).
    sealed class Ring : FrameworkElement
    {
        static readonly DependencyProperty FractionProperty = DependencyProperty.Register("Fraction", typeof(double), typeof(Ring),
            new FrameworkPropertyMetadata(0.0, FrameworkPropertyMetadataOptions.AffectsRender));

        readonly double thickness;
        readonly bool hasTrack;
        Color from, to;
        double target = double.NaN;

        public Ring(double diameter, double thickness, bool hasTrack)
        {
            Width = Height = diameter;
            this.thickness = thickness;
            this.hasTrack = hasTrack;
            VerticalAlignment = VerticalAlignment.Center;
            HorizontalAlignment = HorizontalAlignment.Center;
        }

        public void Set(double fraction, Color from, Color to)
        {
            fraction = Math.Min(Math.Max(fraction, 0), 1);
            if (fraction == target) return;
            this.from = from;
            this.to = to;
            if (double.IsNaN(target)) SetValue(FractionProperty, fraction);
            else BeginAnimation(FractionProperty, Ui.Ease(fraction, 0.5));
            target = fraction;
        }

        protected override void OnRender(DrawingContext dc)
        {
            var center = new Point(Width / 2, Height / 2);
            var radius = Width / 2;
            if (hasTrack) dc.DrawEllipse(null, new Pen(Theme.Track, thickness), center, radius, radius);
            var fraction = (double)GetValue(FractionProperty);
            if (fraction <= 0) return;
            var steps = Math.Max((int)(fraction * 40), 1);
            Func<double, Point> at = t => new Point(center.X + radius * Math.Sin(t * 2 * Math.PI), center.Y - radius * Math.Cos(t * 2 * Math.PI));
            for (var i = 0; i < steps; i++)
            {
                var pen = new Pen(Theme.Solid(Theme.Mix(from, to, steps == 1 ? 1 : i / (steps - 1.0))), thickness) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
                dc.DrawLine(pen, at(fraction * i / steps), at(fraction * (i + 1) / steps));
            }
        }
    }

    /// Small capsule button with an icon drawn to match the Mac's.
    sealed class Pill : Button
    {
        public Pill(string title, string icon, Action action, bool prominent = false)
        {
            var glyph = new Path { Data = Geometry.Parse(icon), VerticalAlignment = VerticalAlignment.Center };
            var label = new TextBlock { Text = title, FontFamily = Theme.Sans, FontSize = 11, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            var body = new Border { Height = 24, CornerRadius = new CornerRadius(12), Padding = new Thickness(12, 0, 12, 1), Child = new HStack(4, glyph, label) };
            System.Windows.Automation.AutomationProperties.SetName(this, title);
            Ui.MakePlain(this, body, action, hovered =>
            {
                label.Foreground = glyph.Fill = prominent ? Theme.OnAccent : hovered ? Theme.Primary : Theme.Secondary;
                body.Background = prominent ? (hovered ? Theme.Claude : Theme.ClaudeSoft) : (hovered ? Theme.Rail : Theme.Track);
            });
        }

        public const string Play = "M0,0 L7.5,4.5 0,9 Z";
        public const string Stop = "M1,0 H7 A1,1 0 0 1 8,1 V7 A1,1 0 0 1 7,8 H1 A1,1 0 0 1 0,7 V1 A1,1 0 0 1 1,0 Z";
        public const string Info = "F0 M5,0 A5,5 0 1 1 4.99,0 Z M5,1.1 A3.9,3.9 0 1 0 5.01,1.1 Z M4.4,4.3 H5.6 V7.6 H4.4 Z M4.35,2.4 H5.65 V3.6 H4.35 Z";
    }

    static class Ui
    {
        public static DoubleAnimation Ease(double to, double seconds)
        {
            return new DoubleAnimation(to, TimeSpan.FromSeconds(seconds)) { EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut } };
        }

        public static TextBlock Text(string text, double size, Brush color, bool medium = false, bool mono = false, bool trim = false)
        {
            return new TextBlock
            {
                Text = text, FontSize = size, Foreground = color, FontFamily = mono ? Theme.Mono : Theme.Sans,
                // Windows' fonts have no 500 weight; SemiBold is the closest to the Mac's medium.
                FontWeight = medium ? FontWeights.SemiBold : FontWeights.Normal,
                TextTrimming = trim ? TextTrimming.CharacterEllipsis : TextTrimming.None, VerticalAlignment = VerticalAlignment.Center,
            };
        }

        /// Text that follows `value` on every refresh.
        public static TextBlock Text(Func<string> value, double size, Brush color, bool medium = false, bool mono = false, bool trim = false)
        {
            var block = Text("", size, color, medium, mono, trim);
            Live.Bind(() => block.Text = value());
            return block;
        }

        public static TextBlock Icon(string glyph, double size, Brush color)
        {
            return new TextBlock
            {
                Text = glyph, FontFamily = Theme.Icons, FontSize = size, Foreground = color,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            };
        }

        public static StackPanel VStack(double spacing, params UIElement[] children)
        {
            var stack = new StackPanel();
            foreach (var child in children.Where(c => c != null))
                stack.Children.Add(new Border { Child = child, Margin = new Thickness(0, stack.Children.Count == 0 ? 0 : spacing, 0, 0) });
            return stack;
        }

        public static T Pad<T>(T element, double left, double top, double right, double bottom) where T : FrameworkElement
        {
            element.Margin = new Thickness(left, top, right, bottom);
            return element;
        }

        public static T High<T>(T element, double height) where T : FrameworkElement { element.Height = height; return element; }

        /// Equal columns with a gap; `auto` children keep their own width.
        public static Grid Columns(double gap, UIElement[] equal, params UIElement[] auto)
        {
            var grid = new Grid();
            foreach (var child in equal.Concat(auto))
            {
                if (grid.ColumnDefinitions.Count > 0) grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(gap) });
                Grid.SetColumn(child, grid.ColumnDefinitions.Count);
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = auto.Contains(child) ? GridLength.Auto : new GridLength(1, GridUnitType.Star) });
                grid.Children.Add(child);
            }
            return grid;
        }

        public static Border Card(UIElement child, bool highlighted = false)
        {
            var top = highlighted ? Theme.Fade(Theme.ClaudeColor, 0.35) : Theme.Fade(((SolidColorBrush)Theme.Primary).Color, 0.12);
            return new Border
            {
                Padding = new Thickness(11), CornerRadius = new CornerRadius(12), BorderThickness = new Thickness(1), Child = child,
                Background = Theme.Vertical(Theme.CardTopColor, Theme.CardBottom),
                BorderBrush = Theme.Vertical(top, Theme.Fade(((SolidColorBrush)Theme.Primary).Color, 0.04)),
            };
        }

        /// Strips a button down to `body` and restyles it on hover.
        public static void MakePlain(Button button, FrameworkElement body, Action action, Action<bool> style)
        {
            button.Template = new ControlTemplate(typeof(Button)) { VisualTree = new FrameworkElementFactory(typeof(ContentPresenter)) };
            button.Content = body;
            button.VerticalAlignment = VerticalAlignment.Center;
            button.Focusable = false;
            button.Click += (s, e) => action();
            button.MouseEnter += (s, e) => style(true);
            button.MouseLeave += (s, e) => style(false);
            style(false);
        }
    }

    // MARK: Island content

    /// Builds the content for each mode from the two stores.
    sealed class Views
    {
        const double RowHeight = 16, MeterHeight = 6;
        const int MaxCards = 3, VisibleHistory = 3;

        readonly SessionStore store;
        readonly FocusStore focus;
        readonly Action showInfo, quit;

        public Views(SessionStore store, FocusStore focus, Action showInfo, Action quit)
        {
            this.store = store;
            this.focus = focus;
            this.showInfo = showInfo;
            this.quit = quit;
        }

        static string Since(DateTime at) { return Format.Duration(DateTime.UtcNow - at); }

        /// Changes whenever anything a session's view shows changes, clocks aside.
        static string Key(Session s)
        {
            return s == null ? "" : string.Join("|", s.Id, s.Phase, s.PhaseChangedAt.Ticks, s.Name, s.Cwd, s.Activity, s.LastPrompt, s.Subagents.Length,
                s.History.Length == 0 ? 0 : s.History.Last().At.Ticks);
        }

        static string Headline(Session s)
        {
            return s.Phase == Phase.Working ? s.Activity ?? "Working" : s.Phase == Phase.Waiting ? "Needs your input" : s.Phase == Phase.Done ? "Done" : "Ready";
        }

        // MARK: Top row

        /// Collapsed: one glyph per side, plus a symmetric outer slot per side while subagents run
        /// (left shows their count, right stays empty for balance).
        public FrameworkElement CompactRow()
        {
            var row = new Grid { Height = Layout.NotchHeight + Layout.CollapsedDrop };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Layout.NotchWidth) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            const double glyph = Layout.GlyphSize + 2 * Layout.GlyphInset;

            var left = new HStack(0,
                new Live(() => store.SubagentCount == 0 ? "" : store.SubagentCount.ToString(), () => store.SubagentCount == 0 ? null : new Viewbox
                {
                    Child = Ui.Text(store.SubagentCount.ToString(), 11, Theme.Secondary, true, true), StretchDirection = StretchDirection.DownOnly,
                    Width = Layout.GlyphSize, Margin = new Thickness(Layout.GlyphInset, 0, 0, 0), ToolTip = Agents() + " running",
                }),
                new Live(() => IndicatorKey(store.Primary), () => Indicator(store.Primary)) { Width = glyph });
            var right = new HStack(0, new Border { Width = glyph, Child = DualRing() }, new Live(() => store.SubagentCount > 0 ? "+" : "",
                () => store.SubagentCount == 0 ? null : new Border { Width = Layout.SlotWidth }));
            Grid.SetColumn(right, 2);
            row.Children.Add(left);
            row.Children.Add(right);
            return row;
        }

        /// Hover/expanded: status + one-liner left, usage gauges right.
        public FrameworkElement WideRow()
        {
            const double wing = Layout.WingWidth - Layout.EarRadius;
            var left = new Live(() => Key(store.Primary) + "+" + store.Sessions.Count, () => store.Primary == null ? null : Ui.Pad(new HStack(8,
                Indicator(store.Primary),
                Ui.Text(Headline(store.Primary), 12, Theme.Primary, true, trim: true),
                store.Sessions.Count > 1 ? Ui.Text("+" + (store.Sessions.Count - 1), 11, Theme.Tertiary, mono: true) : null), 14, 0, 8, 0)) { Width = wing };
            var right = new Border { Width = wing, Child = Ui.Pad(new HStack(8, new HStack.Spacer(), Gauge("5h", FiveHour), Gauge("Week", Week)), 0, 0, 14, 0) };
            return new HStack(0, left, new Border { Width = Layout.NotchWidth }, right) { Height = Layout.NotchHeight, HorizontalAlignment = HorizontalAlignment.Center };
        }

        string Agents() { return store.SubagentCount + " subagent" + (store.SubagentCount == 1 ? "" : "s"); }

        static string IndicatorKey(Session s) { return s == null ? "" : s.Phase + "|" + s.PhaseChangedAt.Ticks; }

        /// Orange spinner while working, pulsing mark while blocked on you, a check when finished.
        static FrameworkElement Indicator(Session s)
        {
            if (s == null) return null;
            const double size = Layout.GlyphSize;
            var box = new Grid { Width = size, Height = size, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };
            if (s.Phase == Phase.Idle)
            {
                box.Children.Add(new Ellipse { Fill = Theme.Ready, Width = size / 2, Height = size / 2 });
                return box;
            }
            if (s.Phase == Phase.Working)
            {
                var ring = new Ring(size, size / 6, false);
                ring.Set(0.7, Theme.Mix(Colors.Black, Theme.ClaudeColor, 0.35), Theme.ClaudeColor);
                box.Children.Add(ring);
                // Angle from the clock, so a rebuilt spinner carries on instead of jumping back.
                var start = DateTime.UtcNow.TimeOfDay.TotalSeconds % 0.9 / 0.9 * 360;
                var spin = new DoubleAnimation(start, start + 360, TimeSpan.FromSeconds(0.9)) { RepeatBehavior = RepeatBehavior.Forever };
                Timeline.SetDesiredFrameRate(spin, 30);
                box.RenderTransformOrigin = new Point(0.5, 0.5);
                box.RenderTransform = new RotateTransform();
                box.RenderTransform.BeginAnimation(RotateTransform.AngleProperty, spin);
                return box;
            }
            var waiting = s.Phase == Phase.Waiting;
            box.Children.Add(new Ellipse { Fill = waiting ? Theme.Waiting : Theme.Ready });
            box.Children.Add(new Path
            {
                Data = Geometry.Parse(waiting ? "M6,3 V6.6 M6,8.8 V8.9" : "M3.6,6.3 L5.3,8 8.4,4.3"), Stroke = Brushes.Black, StrokeThickness = 1.4,
                StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round,
            });
            if (waiting)
            {
                var pulse = new DoubleAnimation(1, 0.35, TimeSpan.FromSeconds(0.8)) { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever, EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut } };
                Timeline.SetDesiredFrameRate(pulse, 30);
                box.BeginAnimation(UIElement.OpacityProperty, pulse);
            }
            else if (DateTime.UtcNow - s.PhaseChangedAt < TimeSpan.FromSeconds(1))
            {
                box.RenderTransformOrigin = new Point(0.5, 0.5);
                var scale = new ScaleTransform();
                var bounce = new DoubleAnimation(1, 0.8, TimeSpan.FromSeconds(0.15)) { AutoReverse = true, EasingFunction = new SineEase() };
                scale.BeginAnimation(ScaleTransform.ScaleXProperty, bounce);
                scale.BeginAnimation(ScaleTransform.ScaleYProperty, bounce);
                box.RenderTransform = scale;
            }
            return box;
        }

        // MARK: Usage

        UsageWindow FiveHour() { return store.Usage == null ? null : store.Usage.FiveHour; }
        UsageWindow Week() { return store.Usage == null ? null : store.Usage.SevenDay; }
        static string Percent(UsageWindow window) { return window == null ? "–" : Format.Percent(window.Used); }

        static string Reset(UsageWindow window)
        {
            return window == null || window.ResetsAt == null ? null : "Resets in " + Format.Duration(window.ResetsAt.Value - DateTime.UtcNow);
        }

        static Ring UsageRing(Func<UsageWindow> window, double diameter, double thickness)
        {
            var ring = new Ring(diameter, thickness, true);
            Live.Bind(() =>
            {
                var used = window() == null ? 0 : window().Used;
                ring.Set(used / 100, Theme.UsageFrom(used), Theme.UsageTo(used));
            });
            return ring;
        }

        /// Outer = 5-hour window, inner = weekly.
        FrameworkElement DualRing()
        {
            const double size = Layout.GlyphSize + 1;
            var rings = new Grid { VerticalAlignment = VerticalAlignment.Center };
            rings.Children.Add(UsageRing(FiveHour, size, 1.8));
            rings.Children.Add(UsageRing(Week, size - 6, 1.8));
            return rings;
        }

        static FrameworkElement Gauge(string label, Func<UsageWindow> window)
        {
            var percent = Ui.Text(() => Percent(window()), 11, Theme.Secondary, mono: true);
            return new HStack(4, UsageRing(window, 12, 2), Ui.Text(label, 11, Theme.Tertiary, mono: true), percent);
        }

        Forecast FiveHourForecast() { return Forecast.Project(FiveHour(), Forecast.FiveHours, focus.Current == null ? null : focus.Current.Baseline, DateTime.UtcNow); }

        /// Always the window average: a short burst extrapolated over days assumes nobody sleeps.
        Forecast WeekForecast() { return Forecast.Project(Week(), Forecast.Week, null, DateTime.UtcNow); }

        /// "5h limit at 15:42 · in 1h 12m", "Week ≈ 48% at reset", "5h limit reached"; without a label "Limit at …".
        static string ForecastLine(string label, UsageWindow window, Forecast forecast)
        {
            if (forecast == null) return null;
            var prefix = label == null ? "" : label + " ";
            string text;
            switch (forecast.Projection)
            {
                case Projection.HitsLimit:
                    var at = forecast.LimitAt.ToLocalTime();
                    var clock = at.ToString(at.Date == DateTime.Today ? "t" : "ddd ", CultureInfo.CurrentCulture) + (at.Date == DateTime.Today ? "" : at.ToString("t", CultureInfo.CurrentCulture));
                    text = prefix + "limit at " + clock + " · in " + Format.Duration(forecast.LimitAt - DateTime.UtcNow);
                    break;
                case Projection.AtLimit: text = prefix + "limit reached"; break;
                case Projection.StaysUnder: text = prefix + "≈ " + Format.Percent(forecast.PercentAtReset) + " at reset"; break;
                default:
                    var reset = Reset(window);
                    text = reset == null ? null : label == null ? reset : label + " · " + reset.ToLowerInvariant();
                    break;
            }
            return string.IsNullOrEmpty(text) ? null : char.ToUpper(text[0]) + text.Substring(1);
        }

        static bool IsWarning(Forecast f) { return f != null && (f.Projection == Projection.HitsLimit || f.Projection == Projection.AtLimit); }

        static TextBlock ForecastText(Func<string> text, Func<Forecast> forecast, bool trim = false)
        {
            var block = Ui.Text(() => text() ?? "", 11, Theme.Tertiary, trim: trim);
            Live.Bind(() => block.Foreground = IsWarning(forecast()) ? Theme.Danger : Theme.Tertiary);
            return block;
        }

        // MARK: Hover

        public FrameworkElement Hover()
        {
            return Ui.Pad(Ui.VStack(4,
                new Live(() => Key(store.Primary) + "+" + store.Sessions.Count + "+" + store.SubagentCount, () => HoverSession(store.Primary)),
                Ui.High(ForecastRow(), RowHeight),
                Ui.Pad(FocusBar(), 0, 8, 0, 0)), 24, 8, 24, 16);
        }

        UIElement HoverSession(Session s)
        {
            if (s == null) return Ui.Pad(Ui.Text("No Claude session open", 13, Theme.Primary, true), 0, 0, 0, 4);
            var title = Ui.Text(s.Phase == Phase.Waiting ? s.Activity ?? "Needs your input" : Headline(s), 13, Theme.Primary, true, trim: true);
            title.TextWrapping = TextWrapping.Wrap;
            title.MaxHeight = 36;

            var step = s.Phase == Phase.Working ? s.History.LastOrDefault() : null;
            var others = store.Sessions.Count - 1;
            return Ui.VStack(4,
                Ui.Pad(title, 0, 0, 0, 4),
                Ui.High(new HStack(8, Ui.Text(s.Title, 12, Theme.Secondary, trim: true), Ui.Text(s.ProjectName, 12, Theme.Tertiary, trim: true),
                    new HStack.Spacer(), Clock(s)), RowHeight),
                // How long the current step has been going tells a long build from a hang.
                step == null && store.SubagentCount == 0 && others == 0 ? null : Ui.High(new HStack(8,
                    Ui.Text(() => string.Join(" · ", new[]
                    {
                        store.SubagentCount > 0 ? Agents() + " running" : null, step == null ? null : "step " + Since(step.At),
                    }.Where(p => p != null)), 11, Theme.Tertiary),
                    new HStack.Spacer(),
                    others > 0 ? Ui.Text("+" + others + " more · click to expand", 11, Theme.Tertiary) : null), RowHeight));
        }

        static TextBlock Clock(Session s) { return Ui.Text(() => Theme.Label(s.Phase) + " " + Since(s.PhaseChangedAt), 11, Theme.Tertiary, mono: true); }

        FrameworkElement ForecastRow()
        {
            Func<string> fiveHour = () => ForecastLine("5h", FiveHour(), FiveHourForecast()), week = () => ForecastLine("Week", Week(), WeekForecast());
            return new Live(() => (fiveHour() != null) + "|" + (week() != null), () =>
            {
                bool hasFiveHour = fiveHour() != null, hasWeek = week() != null;
                return new HStack(8,
                    hasFiveHour ? ForecastText(fiveHour, FiveHourForecast) : null,
                    hasFiveHour && hasWeek ? Ui.Text("·", 11, Theme.Tertiary) : null,
                    hasWeek ? ForecastText(week, WeekForecast, true) : null,
                    hasFiveHour || hasWeek ? null : Ui.Text("Usage appears after Claude's status line updates", 11, Theme.Tertiary),
                    new HStack.Spacer(),
                    Ui.Text(() =>
                    {
                        var f = FiveHourForecast();
                        return f == null || f.Projection == Projection.Unknown ? "" : f.AtFocusPace ? "at focus pace" : "at window pace";
                    }, 11, Theme.Tertiary));
            });
        }

        // MARK: Focus

        static FrameworkElement Dot() { return new Ellipse { Fill = Theme.Claude, Width = 6, Height = 6, VerticalAlignment = VerticalAlignment.Center }; }

        static string Interval(int seconds) { return seconds % 60 == 0 ? seconds / 60 + "m" : seconds + "s"; }

        static string Share(Focus f) { return f.BusyShare == null ? null : Format.Percent(f.BusyShare.Value * 100); }

        /// Start a focus, or while one runs, its live state plus Info / End.
        FrameworkElement FocusBar()
        {
            return Ui.High(new Live(() => focus.IsActive.ToString(), () =>
            {
                var f = focus.Current;
                if (f == null)
                    return new HStack(8, Ui.Text(() => "Nudges you every " + Interval(Preferences.NudgeSeconds) + " while Claude waits on you", 11, Theme.Tertiary, trim: true),
                        new HStack.Spacer(), new Pill("Start focus", Pill.Play, focus.Start, true));
                var status = Ui.Text(() => f.NeedsYouSince != null ? "Claude waiting on you " + Since(f.NeedsYouSince.Value)
                    : (Share(f) == null ? "" : "busy " + Share(f) + " · ") + f.TurnsCompleted + " turn" + (f.TurnsCompleted == 1 ? "" : "s"), 11, Theme.Tertiary, mono: true, trim: true);
                Live.Bind(() => status.Foreground = f.NeedsYouSince != null ? Theme.Claude : Theme.Tertiary);
                return new HStack(8, Dot(), Ui.Text(() => "Focus " + Format.Duration(f.Duration(DateTime.UtcNow)), 11, Theme.Primary, mono: true), status,
                    new HStack.Spacer(), new Pill("Info", Pill.Info, showInfo), new Pill("End", Pill.Stop, focus.Stop));
            }), 24);
        }

        /// The running (or last) focus at a glance.
        UIElement FocusCard()
        {
            var f = focus.Current ?? focus.LastEnded;
            var title = Ui.Text(() => f == null ? "Focus"
                : f.EndedAt == null ? "Focus · " + Format.Duration(f.Duration(DateTime.UtcNow))
                : "Last focus · " + Format.Duration(f.Duration(DateTime.UtcNow)) + ", ended " + Since(f.EndedAt.Value) + " ago", 13, Theme.Primary, true);
            return Ui.Card(Ui.VStack(12,
                new HStack(8, focus.IsActive ? Dot() : null, title, new HStack.Spacer(),
                    focus.IsActive ? new Pill("End focus", Pill.Stop, focus.Stop) : new Pill("Start focus", Pill.Play, focus.Start, true)),
                f == null ? null : Ui.Columns(24, new UIElement[]
                {
                    Stat("Claude busy", () => Share(f) ?? "–"),
                    Stat("Turns finished", () => f.TurnsCompleted.ToString()),
                    Stat("Avg hand-back", () => f.AverageHandoff == null ? "–" : Format.Duration(f.AverageHandoff.Value)),
                    Stat("Nudges", () => f.NudgeCount.ToString()),
                })), focus.IsActive);
        }

        static UIElement Stat(string label, Func<string> value)
        {
            return Ui.VStack(4, Ui.High(Ui.Text(value, 20, Theme.Primary, true), 24), Ui.High(Ui.Text(label, 11, Theme.Tertiary), 15));
        }

        // MARK: Expanded

        public FrameworkElement Expanded()
        {
            return Ui.Pad(Ui.VStack(20,
                Ui.VStack(8,
                    new Live(() => focus.IsActive + "|" + (focus.LastEnded == null), FocusCard),
                    new Live(() => string.Join("\n", store.Sessions.Select(Key)), Cards)),
                Ui.Pad(Ui.Columns(24, new[] { Meter("5h limit", FiveHour, FiveHourForecast), Meter("Week limit", Week, WeekForecast) }, QuitButton()), 4, 0, 4, 0)),
                24, 8, 24, 20);
        }

        UIElement Cards()
        {
            var extra = store.Sessions.Count - MaxCards;
            return Ui.VStack(8, store.Sessions.Take(MaxCards).Select(SessionCard).Concat(new UIElement[]
            {
                extra <= 0 ? null : new Border { Height = RowHeight, HorizontalAlignment = HorizontalAlignment.Center, Child = Ui.Text("+" + extra + " more sessions", 11, Theme.Tertiary) },
            }).ToArray());
        }

        static UIElement SessionCard(Session s)
        {
            var path = s.Cwd.StartsWith(Paths.Home, StringComparison.OrdinalIgnoreCase) ? "~" + s.Cwd.Substring(Paths.Home.Length) : s.Cwd;
            if (path.Length > 44) path = "…" + path.Substring(path.Length - 43);
            var agents = s.Subagents.Length == 0 ? null : new HStack(4, Ui.Icon("\uE716", 11, Theme.Secondary), Ui.Text(s.Subagents.Length.ToString(), 11, Theme.Secondary, mono: true)) { ToolTip = "Subagents running" };
            var recent = s.History.Reverse().Take(VisibleHistory).ToArray();
            return Ui.Card(Ui.VStack(8,
                Ui.High(new HStack(8, Indicator(s), Ui.Text(s.Title, 13, Theme.Primary, true, trim: true), Ui.Text(path, 11, Theme.Tertiary, trim: true),
                    new HStack.Spacer(), agents, Clock(s)), RowHeight),
                Ui.VStack(4,
                    Ui.High(Ui.Text(s.Phase == Phase.Done ? "Finished" : s.Activity ?? Headline(s), 12, Theme.Primary, trim: true), RowHeight),
                    s.LastPrompt == null ? null : Ui.High(new HStack(8, Ui.Text("›", 11, Theme.Claude, mono: true), Ui.Text(s.LastPrompt, 11, Theme.Secondary, mono: true, trim: true)), RowHeight)),
                recent.Length == 0 ? null : Ui.VStack(0, recent.Select((entry, i) => HistoryRow(entry, i, recent.Length, s.Phase == Phase.Working && i == 0)).ToArray())));
        }

        /// A step on the thin vertical rail, newest on top; the live one is lit in Claude orange.
        static UIElement HistoryRow(ActivityEntry entry, int index, int count, bool isCurrent)
        {
            var icon = new Grid { Width = 12, Height = 20 };
            if (index > 0) icon.Children.Add(new Rectangle { Width = 1, Height = 10, Fill = Theme.Rail, VerticalAlignment = VerticalAlignment.Top });
            if (index < count - 1) icon.Children.Add(new Rectangle { Width = 1, Height = 10, Fill = Theme.Rail, VerticalAlignment = VerticalAlignment.Bottom });
            icon.Children.Add(new Border { Width = 12, Height = 12, Background = Theme.CardTop, Child = Ui.Icon(Theme.Icon(entry.Tool), 10, isCurrent ? Theme.Claude : Theme.Tertiary) });
            return Ui.High(new HStack(8, icon, Ui.Text(entry.Text, 11, isCurrent ? Theme.Secondary : Theme.Tertiary, trim: true), new HStack.Spacer(),
                Ui.Text(() => Since(entry.At) + " ago", 11, Theme.Tertiary, mono: true)), 20);
        }

        /// Label, large figure, gradient meter, reset countdown, forecast.
        static UIElement Meter(string title, Func<UsageWindow> window, Func<Forecast> forecast)
        {
            var fill = new Border { CornerRadius = new CornerRadius(MeterHeight / 2), HorizontalAlignment = HorizontalAlignment.Left, Width = 0 };
            var track = new Grid { Height = MeterHeight };
            track.Children.Add(new Border { CornerRadius = new CornerRadius(MeterHeight / 2), Background = Theme.Track });
            track.Children.Add(fill);
            var shown = double.NaN;
            Action update = () =>
            {
                var used = window() == null ? 0 : window().Used;
                var width = used <= 0 ? 0 : Math.Max(track.ActualWidth * Math.Min(used / 100, 1), MeterHeight);
                if (track.ActualWidth == 0 || width == shown) return;
                fill.Background = new LinearGradientBrush(Theme.UsageFrom(used), Theme.UsageTo(used), 0);
                if (double.IsNaN(shown)) fill.Width = width; else fill.BeginAnimation(FrameworkElement.WidthProperty, Ui.Ease(width, 0.5));
                shown = width;
            };
            track.SizeChanged += (s, e) => update();
            Live.Bind(update);

            var figure = Ui.Text(() => Percent(window()), 20, Theme.Primary, true);
            Live.Bind(() => figure.Foreground = window() == null ? Theme.Tertiary : Theme.Primary);
            var label = Ui.Text(title, 12, Theme.Secondary);
            label.VerticalAlignment = VerticalAlignment.Bottom;
            // The reset countdown is already shown, so an unknown projection adds nothing.
            Func<string> line = () => forecast() == null || forecast().Projection == Projection.Unknown ? null : ForecastLine(null, window(), forecast());
            return Ui.VStack(8,
                Ui.High(new HStack(0, Ui.Pad(label, 0, 0, 0, 2), new HStack.Spacer(), figure), 24),
                track,
                Ui.VStack(4, Ui.High(Ui.Text(() => Reset(window()) ?? "No data yet", 11, Theme.Tertiary, trim: true), 15),
                    new Live(() => (line() != null).ToString(), () => line() == null ? null : Ui.High(ForecastText(line, forecast, true), 15))));
        }

        UIElement QuitButton()
        {
            var icon = Ui.Icon("\uE7E8", 12, Theme.Tertiary);
            var body = new Border { Width = 24, Height = 24, CornerRadius = new CornerRadius(6), Child = icon };
            var button = new Button { ToolTip = "Quit Seshicator" };
            System.Windows.Automation.AutomationProperties.SetName(button, "Quit Seshicator");
            Ui.MakePlain(button, body, quit, hovered =>
            {
                icon.Foreground = hovered ? Theme.Primary : Theme.Tertiary;
                body.Background = hovered ? Theme.Track : Brushes.Transparent;
            });
            button.VerticalAlignment = VerticalAlignment.Top;
            return button;
        }
    }
}
