import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var launchAtLogin: LaunchAtLogin
    @Bindable var focus: FocusSettings

    var body: some View {
        Form {
            focusSection
            Section {
            Toggle("Launch on startup", isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            ))
            if launchAtLogin.needsApproval {
                HStack {
                    Text("Allow Claudicator in Login Items to finish.")
                        .foregroundStyle(.secondary)
                    Button("Open Settings") { launchAtLogin.openLoginItemsSettings() }
                }
                .font(.callout)
            }
            if let error = launchAtLogin.errorMessage {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            }
        }
        .formStyle(.grouped)
        .frame(width: 340)
        .fixedSize()
        .onAppear { launchAtLogin.refresh() }
    }

    private var focusSection: some View {
        Section {
            Picker("Nudge every", selection: $focus.nudgeInterval) {
                ForEach(FocusSettings.intervalChoices, id: \.self) { Text(FocusText.interval($0)).tag($0) }
            }
            Toggle("Play a sound with each nudge", isOn: $focus.isSoundEnabled)
                .help("Also plays when the island peeks out over a fullscreen app because Claude finished or needs you.")
            if focus.isSoundEnabled {
                HStack {
                    Picker("Sound", selection: $focus.soundName) {
                        ForEach(FocusSettings.soundChoices, id: \.self) { Text($0).tag($0) }
                    }
                    Button {
                        FocusStore.play(focus.soundName)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                    }
                    .buttonStyle(.borderless)
                    .help("Preview sound")
                }
            }
        } header: {
            Text("Focus")
        } footer: {
            Text("While a focus runs, the island pulses whenever Claude has been waiting on you this long.")
                .foregroundStyle(.secondary)
        }
    }
}

/// Owns the single settings window; brings it forward even though the app has no Dock icon.
@MainActor
final class SettingsWindowController {
    private let launchAtLogin: LaunchAtLogin
    private let focusSettings: FocusSettings
    private var window: NSWindow?

    init(launchAtLogin: LaunchAtLogin, focusSettings: FocusSettings) {
        self.launchAtLogin = launchAtLogin
        self.focusSettings = focusSettings
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(launchAtLogin: launchAtLogin, focus: focusSettings)))
        window.title = "Claudicator Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
