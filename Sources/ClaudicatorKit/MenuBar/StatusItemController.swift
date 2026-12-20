import AppKit

/// Menu bar icon (top right) with Settings… and Quit.
@MainActor
final class StatusItemController: NSObject {
    private static let symbolName = "rectangle.topthird.inset.filled"

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let settings: SettingsWindowController

    init(settings: SettingsWindowController) {
        self.settings = settings
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: Self.symbolName, accessibilityDescription: "Claudicator")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Claudicator"
        }
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Settings…", action: #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit Claudicator", action: #selector(quit), key: "q"))
        return menu
    }

    private func item(_ title: String, action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
