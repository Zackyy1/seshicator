#if DEBUG
import AppKit
import ClaudicatorCore
import Observation
import SwiftUI

/// Debug aid: `Claudicator --promo <timeline.json>` opens a 540×960 pt (1080×1920 px) stage and plays
/// the scripted story with the real island on a virtual MacBook, timed to a voiceover. Fake data only.
/// Prints `PROMO_RECT x,y,w,h` (top-left origin) for `screencapture -v -R`, and `PING <seconds>` for
/// every nudge sound so the mix can place it. A magenta slate shows until t = 0.
public enum PromoStage {
    static let size = CGSize(width: 540, height: 960)
    static let leadIn: TimeInterval = 2.5

    @MainActor
    public static func run(timelinePath: String) -> Never {
        guard let timeline = PromoTimeline.load(path: timelinePath) else {
            FileHandle.standardError.write(Data("cannot read timeline \(timelinePath)\n".utf8))
            exit(1)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let director = PromoDirector(timeline: timeline)
        let window = makeWindow(director: director)
        window.orderFrontRegardless()

        if let screen = window.screen {
            let frame = window.frame
            emit("PROMO_RECT \(Int(frame.minX)),\(Int(screen.frame.maxY - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + leadIn) { director.start() }
        app.run()
        exit(0)
    }

    static func emit(_ line: String) {
        print(line)
        fflush(stdout)
    }

    @MainActor
    private static func makeWindow(director: PromoDirector) -> NSWindow {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let origin = CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height - 8)
        let window = NSWindow(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = true
        window.hasShadow = false
        window.contentView = NSHostingView(rootView: PromoView(director: director))
        return window
    }
}

/// Voiceover lines with their measured start/end, written by the TTS script.
struct PromoTimeline: Decodable {
    struct Line: Decodable {
        let caption: String
        let accent: String
        let start: TimeInterval
        let end: TimeInterval
        var duration: TimeInterval { end - start }
    }

    let total: TimeInterval
    let lines: [Line]

    static func load(path: String) -> PromoTimeline? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        do {
            return try JSONDecoder().decode(PromoTimeline.self, from: data)
        } catch {
            FileHandle.standardError.write(Data("bad timeline: \(error)\n".utf8))
            return nil
        }
    }
}

struct TermLine: Identifiable, Equatable {
    enum Style { case plain, dim, accent, bright, prompt }
    let id = UUID()
    let text: String
    let style: Style
}

/// Text being typed at the prompt, revealed between `start` and `end`.
struct Typing: Equatable {
    let text: String
    let start: TimeInterval
    let end: TimeInterval
}

struct Chip: Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

/// A shot: the desktop point `focus` is scaled by `scale` and placed at stage point `target`.
/// Every shot keeps the island's full width in frame.
struct Camera: Equatable {
    let scale: CGFloat
    let focus: CGPoint
    let target: CGPoint
    /// How much the desktop behind the island is darkened, so close-ups read as a focus pull.
    var dim: Double = 0

    private static let centerX = PromoDesktop.size.width / 2

    /// The whole laptop.
    static let wide = Camera(scale: 0.335, focus: CGPoint(x: centerX, y: PromoDesktop.size.height / 2),
                             target: CGPoint(x: 270, y: 390))
    /// Notch on top, terminal below; the 1040 pt terminal fits the frame at this scale.
    static let medium = Camera(scale: 0.48, focus: CGPoint(x: centerX, y: 330), target: CGPoint(x: 270, y: 370))
    /// The terminal's latest output, still full width.
    static let terminal = Camera(scale: 0.5, focus: CGPoint(x: centerX, y: 520), target: CGPoint(x: 270, y: 400))
    /// The notch close-up: the opened island (≈555 pt wide) just fits the 540 pt frame.
    static let notch = Camera(scale: 0.95, focus: CGPoint(x: centerX, y: 0), target: CGPoint(x: 270, y: 200), dim: 0.82)
    /// The expanded panel (640 pt wide) fits the frame.
    static let expanded = Camera(scale: 0.76, focus: CGPoint(x: centerX, y: 0), target: CGPoint(x: 270, y: 180), dim: 0.82)
}

/// Plays the scenes against a real SessionStore / FocusStore and publishes what the stage draws.
@MainActor
@Observable
final class PromoDirector {
    static let sessionId = "promo"
    static let cwd = "/Users/demo/shop-app"
    static let chipLifetime: TimeInterval = 1.8

    let timeline: PromoTimeline
    let store = SessionStore()
    let focus: FocusStore
    let ui: NotchUIModel

    private(set) var elapsed: TimeInterval = -1
    private(set) var term: [TermLine] = [
        TermLine(text: "~/shop-app ❯ claude", style: .prompt),
        TermLine(text: "✻ Claude Code", style: .accent),
        TermLine(text: "  cwd: ~/shop-app", style: .dim),
    ]
    private(set) var typing: Typing?
    private(set) var chip: Chip?
    private(set) var camera = Camera.wide

    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var clock: Timer?

    init(timeline: PromoTimeline) {
        self.timeline = timeline
        focus = FocusStore(sessions: store, settings: FocusSettings())
        ui = NotchUIModel(geometry: NotchGeometry(
            screenFrame: CGRect(origin: .zero, size: PromoDesktop.size),
            notchSize: PromoDesktop.notchSize, hasNotch: true))
        setUsage(fiveHour: 41, resetsIn: 9_000)
    }

    func start() {
        startedAt = Date()
        elapsed = 0
        clock = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
        PromoScenes.schedule(on: self)
        at(timeline.total + 0.5) { NSApp.terminate(nil) }
    }

    private func advance() {
        guard let startedAt else { return }
        elapsed = Date().timeIntervalSince(startedAt)
    }

    // MARK: Scheduling

    func at(_ time: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(time, 0)) { MainActor.assumeIsolated(action) }
    }

    func line(_ index: Int) -> PromoTimeline.Line { timeline.lines[index] }

    // MARK: Actions the scenes use

    func type(_ text: String, from start: TimeInterval, to end: TimeInterval) {
        at(start) { [self] in typing = Typing(text: text, start: start, end: end) }
    }

    func commitTyping() {
        if let typing, !typing.text.isEmpty { append(TermLine(text: "› " + typing.text, style: .prompt)) }
        typing = nil
    }

    func append(_ line: TermLine) {
        withAnimation(Metrics.fade) { term.append(line) }
    }

    func showChip(_ text: String, symbol: String) {
        let new = Chip(text: text, symbol: symbol)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { chip = new }
        at(Self.chipLifetime) { [self] in
            if chip == new { withAnimation(Metrics.fade) { chip = nil } }
        }
    }

    func move(_ camera: Camera, duration: TimeInterval = 0.9) {
        withAnimation(.easeInOut(duration: duration)) { self.camera = camera }
    }

    func setMode(_ mode: NotchMode) { ui.mode = mode }

    func hook(_ kind: HookEvent.Kind, tool: String? = nil, activity: String? = nil, prompt: String? = nil, agent: String? = nil) {
        store.receive(.hook(HookEvent(kind: kind, sessionId: Self.sessionId, cwd: Self.cwd, tool: tool,
                                      activity: activity, prompt: prompt, agentId: agent, at: Date())))
    }

    func openSession() {
        hook(.sessionStart)
        store.simulateRegistry([RegistryEntry(pid: 1, sessionId: Self.sessionId, cwd: Self.cwd, name: "Onboarding redesign",
                                              status: nil, kind: "interactive", startedAt: Date(), statusUpdatedAt: nil)])
    }

    func setUsage(fiveHour percent: Double, resetsIn seconds: TimeInterval) {
        store.receive(.usage(UsageSnapshot(
            fiveHour: UsageWindow(usedPercentage: percent, resetsAt: Date().addingTimeInterval(seconds)),
            sevenDay: UsageWindow(usedPercentage: 31, resetsAt: Date().addingTimeInterval(300_000)),
            updatedAt: Date())))
    }

    func ping() {
        focus.simulateNudge()
        FocusStore.play(focus.settings.soundName)
        PromoStage.emit("PING \(String(format: "%.3f", elapsed))")
    }
}
#endif
