import AppKit
import ClaudicatorCore
import Observation

/// Runs the user's focus: ticks once a second while active, nudges (visual + optional sound)
/// whenever Claude has been waiting on the user for a full interval.
@MainActor
@Observable
final class FocusStore {
    static let tickInterval: TimeInterval = 1

    private(set) var current: FocusSession?
    /// The most recently ended focus, kept for the summary in the expanded panel.
    private(set) var lastEnded: FocusSession?
    private(set) var nudge: Flash?

    @ObservationIgnored private let sessions: SessionStore
    @ObservationIgnored let settings: FocusSettings
    @ObservationIgnored private var timer: Timer?

    init(sessions: SessionStore, settings: FocusSettings, current: FocusSession? = nil) {
        self.sessions = sessions
        self.settings = settings
        self.current = current
        self.isActive = current != nil
    }

    /// Stored separately from `current` (which changes every tick) so views that only care
    /// whether a focus runs are not invalidated once a second.
    private(set) var isActive = false

    func start() {
        guard current == nil else { return }
        current = FocusEngine.start(at: Date(), usage: sessions.usage)
        isActive = true
        timer = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        guard let current else { return }
        lastEnded = FocusEngine.end(current, at: Date())
        self.current = nil
        isActive = false
    }

    private func tick() {
        guard let current else { return }
        let result = FocusEngine.tick(current, sessions: sessions.sessions, now: Date(), nudgeInterval: settings.nudgeInterval)
        if result.focus != current { self.current = result.focus }
        if result.shouldNudge { fireNudge() }
    }

    private func fireNudge() {
        nudge = Flash(kind: .nudge)
        guard settings.isSoundEnabled else { return }
        Self.play(settings.soundName)
    }

    #if DEBUG
    /// Fires a nudge immediately (promo stage), without waiting a full interval.
    func simulateNudge() { nudge = Flash(kind: .nudge) }
    #endif

    static func play(_ name: String) {
        guard let sound = NSSound(named: NSSound.Name(name)) else {
            NSLog("Claudicator: system sound %@ not found", name)
            return
        }
        sound.play()
    }
}
