import AppKit
import ClaudicatorCore

/// Tracks whether another app is fullscreen on the notch's display (a show, a video, a game).
/// Rechecks on Space switches and app activation, plus a slow poll for in-place changes
/// such as a browser video entering fullscreen without the app losing focus.
@MainActor
final class FullscreenMonitor {
    private static let pollInterval: TimeInterval = 1.5
    /// Space switches animate; the window list settles only after the slide finishes.
    private static let settleDelay: TimeInterval = 0.7

    private(set) var isActive = false
    /// The notch display's frame in Cocoa coordinates; updated when screens change.
    var screenFrame: CGRect { didSet { check() } }
    var onChange: ((Bool) -> Void)?

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    init(screenFrame: CGRect) {
        self.screenFrame = screenFrame
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkNowAndAfterSettling() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        check()
    }

    private func checkNowAndAfterSettling() {
        check()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in self?.check() }
    }

    private func check() {
        let next = Self.isFullscreen(on: screenFrame, excludingPID: ownPID)
        guard next != isActive else { return }
        isActive = next
        onChange?(next)
    }

    private static func isFullscreen(on cocoaFrame: CGRect, excludingPID pid: Int32) -> Bool {
        guard let primary = NSScreen.screens.first,
              let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return false }
        let screen = FullscreenDetector.coreGraphicsRect(fromCocoa: cocoaFrame, primaryHeight: primary.frame.height)
        return FullscreenDetector.isCovered(screen, by: WindowInfo.parse(raw), excludingPID: pid)
    }
}
