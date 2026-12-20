#if DEBUG
import AppKit
import ClaudicatorCore
import SwiftUI

/// Debug aid: `Claudicator --snapshot <dir>` renders each island state to PNG without
/// needing Screen Recording permission.
public enum SnapshotRenderer {
    @MainActor
    public static func render(to directory: URL) {
        let focus = PreviewData.focus
        let modes: [(String, NotchMode, SessionsState, FocusSession?)] = [
            ("collapsed", .collapsed, PreviewData.state, nil),
            ("collapsed-waiting", .collapsed, PreviewData.state(primaryPhase: .waiting), nil),
            ("collapsed-idle", .collapsed, PreviewData.state(primaryPhase: .idle), nil),
            ("collapsed-subagents", .collapsed, PreviewData.stateWithSubagents, nil),
            ("collapsed-focus", .collapsed, PreviewData.state, focus),
            ("hover", .hover, PreviewData.state, nil),
            ("hover-focus", .hover, PreviewData.stateWithSubagents, focus),
            ("expanded", .expanded, PreviewData.state, nil),
            ("expanded-focus", .expanded, PreviewData.state, focus),
        ]
        for (name, mode, state, focus) in modes {
            // First pass lets the detail report its measured height; the second draws the fitted island.
            let ui = NotchUIModel(geometry: PreviewData.geometry, mode: mode)
            _ = ImageRenderer(content: PreviewData.view(ui: ui, state: state, focus: focus)).cgImage
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let renderer = ImageRenderer(content: PreviewData.view(ui: ui, state: state, focus: focus))
            renderer.scale = 2
            guard let image = renderer.cgImage else {
                NSLog("Snapshot %@ failed", name)
                continue
            }
            let rep = NSBitmapImageRep(cgImage: image)
            let url = directory.appendingPathComponent("\(name).png")
            do {
                try rep.representation(using: .png, properties: [:])?.write(to: url)
            } catch {
                NSLog("Snapshot %@ write failed: %@", name, error.localizedDescription)
            }
        }
    }
}
#endif
