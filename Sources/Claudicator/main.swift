import AppKit
import ClaudicatorKit
import ServiceManagement

MainActor.assumeIsolated {
    #if DEBUG
    let arguments = CommandLine.arguments
    if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
        SnapshotRenderer.render(to: URL(fileURLWithPath: arguments[index + 1]))
        exit(0)
    }
    if let index = arguments.firstIndex(of: "--promo"), index + 1 < arguments.count {
        PromoStage.run(timelinePath: arguments[index + 1])
    }
    #endif

    // Used by scripts/uninstall.sh so no stale login item is left behind.
    if CommandLine.arguments.contains("--unregister-login-item") {
        try? SMAppService.mainApp.unregister()
        exit(0)
    }

    let app = NSApplication.shared
    let controller = AppController()
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    app.run()
}
