import CoreGraphics
import Foundation

/// One on-screen window as the window server reports it (CoreGraphics coordinates, origin top-left).
public struct WindowInfo: Equatable, Sendable {
    public let ownerPID: Int32
    public let layer: Int
    public let bounds: CGRect

    public init(ownerPID: Int32, layer: Int, bounds: CGRect) {
        self.ownerPID = ownerPID
        self.layer = layer
        self.bounds = bounds
    }

    /// Reads `CGWindowListCopyWindowInfo` entries; entries missing a field are skipped.
    public static func parse(_ raw: [[String: Any]]) -> [WindowInfo] {
        raw.compactMap { entry in
            guard let pid = (entry["kCGWindowOwnerPID"] as? NSNumber)?.int32Value,
                  let layer = (entry["kCGWindowLayer"] as? NSNumber)?.intValue,
                  let boundsDict = entry["kCGWindowBounds"] as? [String: Any],
                  let bounds = rect(from: boundsDict)
            else { return nil }
            return WindowInfo(ownerPID: pid, layer: layer, bounds: bounds)
        }
    }

    private static func rect(from dict: [String: Any]) -> CGRect? {
        let values = ["X", "Y", "Width", "Height"].compactMap { (dict[$0] as? NSNumber)?.doubleValue }
        guard values.count == 4 else { return nil }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }
}

/// Decides whether another app is fullscreen on a given display.
///
/// Window size alone is ambiguous on notched Macs: a fullscreen app sits below the notch with
/// exactly the frame of a maximized window. What tells them apart is the backdrop macOS puts
/// behind a fullscreen window (layer -1, covering the whole display), or an app that covers the
/// whole display itself (games, apps drawing into the notch area).
public enum FullscreenDetector {
    /// Backdrop of a fullscreen space (-1) and normal app content (0). System chrome sits above.
    static let coveringLayers = -1...0
    /// Window frames come back with fractional points on scaled displays.
    static let tolerance: CGFloat = 1

    public static func isCovered(_ screen: CGRect, by windows: [WindowInfo], excludingPID ownPID: Int32) -> Bool {
        let target = screen.insetBy(dx: tolerance, dy: tolerance)
        return windows.contains { window in
            window.ownerPID != ownPID
                && coveringLayers.contains(window.layer)
                && window.bounds.contains(target)
        }
    }

    /// Converts an `NSScreen.frame` (origin bottom-left of the primary display, y up) to the
    /// window server's space (origin top-left of the primary display, y down).
    public static func coreGraphicsRect(fromCocoa frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}
