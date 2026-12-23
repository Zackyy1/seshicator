import Foundation
import Observation
import ServiceManagement

/// Registers the app as a login item via SMAppService (works for the bundled app only).
@MainActor
@Observable
final class LaunchAtLogin {
    private static let configuredKey = "launchAtLoginConfigured"

    private(set) var isEnabled = false
    private(set) var needsApproval = false
    private(set) var errorMessage: String?

    init() {
        refresh()
    }

    /// First launch: turn it on by default. Afterwards the user's choice is left alone.
    func enableByDefaultOnFirstLaunch() {
        // Opened straight from the disk image or Downloads, the app has no lasting path to register yet.
        let path = Bundle.main.bundlePath
        guard !path.hasPrefix("/Volumes/"), !path.contains("/AppTranslocation/") else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.configuredKey) else { return }
        defaults.set(true, forKey: Self.configuredKey)
        setEnabled(true)
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't \(enabled ? "enable" : "disable") launch on startup: \(error.localizedDescription)"
            NSLog("Seshicator: login item change failed: %@", error.localizedDescription)
        }
        refresh()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }
}
