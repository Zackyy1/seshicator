import CoreGraphics
import Testing
@testable import ClaudicatorCore

@Suite struct FullscreenDetectorTests {
    // Notched 14" MacBook in CoreGraphics coordinates (origin top-left); menu bar 39pt tall.
    private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
    private let ownPID: Int32 = 42
    private let otherPID: Int32 = 7

    private func window(_ bounds: CGRect, layer: Int = 0, pid: Int32 = 7) -> WindowInfo {
        WindowInfo(ownerPID: pid, layer: layer, bounds: bounds)
    }

    @Test func fullscreenBackdropCoversScreen() {
        // A native fullscreen app sits below the notch, with a backdrop window behind it at layer -1.
        let windows = [
            window(CGRect(x: 0, y: 39, width: 1800, height: 1130)),
            window(CGRect(x: 0, y: 0, width: 1800, height: 1169), layer: -1),
        ]
        #expect(FullscreenDetector.isCovered(screen, by: windows, excludingPID: ownPID))
    }

    @Test func maximizedWindowBelowMenuBarIsNotFullscreen() {
        let windows = [window(CGRect(x: 0, y: 39, width: 1800, height: 1130))]
        #expect(!FullscreenDetector.isCovered(screen, by: windows, excludingPID: ownPID))
    }

    @Test func contentWindowCoveringWholeScreenIsFullscreen() {
        // Games and apps that draw into the notch area cover the screen at layer 0 directly.
        let windows = [window(screen)]
        #expect(FullscreenDetector.isCovered(screen, by: windows, excludingPID: ownPID))
    }

    @Test func ignoresOwnWindows() {
        let windows = [window(screen, pid: ownPID)]
        #expect(!FullscreenDetector.isCovered(screen, by: windows, excludingPID: ownPID))
    }

    @Test func ignoresSystemOverlaysAboveNormalLayer() {
        // The menu bar, Dock and similar system windows live above layer 0.
        let windows = [window(screen, layer: 24), window(screen, layer: 20)]
        #expect(!FullscreenDetector.isCovered(screen, by: windows, excludingPID: ownPID))
    }

    @Test func fullscreenOnAnotherDisplayDoesNotCount() {
        let external = CGRect(x: 1800, y: -200, width: 2560, height: 1440)
        let windows = [window(external, layer: -1), window(external)]
        #expect(!FullscreenDetector.isCovered(screen, by: windows, excludingPID: ownPID))
    }

    @Test func toleratesSubpointRounding() {
        let windows = [window(CGRect(x: 0.5, y: 0, width: 1799.5, height: 1168.6), layer: -1)]
        #expect(FullscreenDetector.isCovered(screen, by: windows, excludingPID: ownPID))
    }

    @Test func parsesWindowServerDictionaries() {
        let raw: [[String: Any]] = [
            ["kCGWindowOwnerPID": 7, "kCGWindowLayer": -1,
             "kCGWindowBounds": ["X": 0, "Y": 0, "Width": 1800, "Height": 1169]],
            ["kCGWindowOwnerPID": 7], // malformed entries are skipped
        ]
        let windows = WindowInfo.parse(raw)
        #expect(windows == [WindowInfo(ownerPID: 7, layer: -1, bounds: screen)])
    }

    @Test func convertsCocoaFrameToCoreGraphics() {
        // An external display placed above the built-in one (Cocoa: y grows upward).
        let cocoa = CGRect(x: 0, y: 1169, width: 2560, height: 1440)
        let converted = FullscreenDetector.coreGraphicsRect(fromCocoa: cocoa, primaryHeight: 1169)
        #expect(converted == CGRect(x: 0, y: -1440, width: 2560, height: 1440))
    }
}
