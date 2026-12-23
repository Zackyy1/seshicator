import AppKit
import SeshicatorCore

/// Wires the socket server, session store, notch panel and menu bar item together.
@MainActor
public final class AppController: NSObject, NSApplicationDelegate {
    private var store: SessionStore?
    private var focus: FocusStore?
    private var server: SocketServer?
    private var panelController: NotchPanelController?
    private var statusItem: StatusItemController?

    override public init() {}

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let socketPath = Paths.socket.path
        if SocketServer.isServing(path: socketPath) {
            NSLog("Seshicator is already running; exiting.")
            NSApp.terminate(nil)
            return
        }
        do {
            try FileManager.default.createDirectory(at: Paths.appSupport, withIntermediateDirectories: true)
        } catch {
            NSLog("Seshicator: cannot create %@: %@", Paths.appSupport.path, error.localizedDescription)
        }

        HookSetup.runIfNeeded()

        let store = SessionStore(state: SessionsState(usage: UsageCache.load()))
        store.onUsageChange = { UsageCache.save($0) }

        let server = SocketServer(path: socketPath) { [weak store] message in
            MainActor.assumeIsolated { store?.receive(message) }
        }
        do {
            try server.start()
        } catch {
            // Still useful without live hooks: the registry poll keeps running/idle state.
            NSLog("Seshicator: socket unavailable (%@); falling back to registry polling only.", String(describing: error))
        }

        let focus = FocusStore(sessions: store, settings: FocusSettings())
        self.store = store
        self.focus = focus
        self.server = server
        self.panelController = NotchPanelController(store: store, focus: focus)
        store.start()

        let launchAtLogin = LaunchAtLogin()
        launchAtLogin.enableByDefaultOnFirstLaunch()
        self.statusItem = StatusItemController(settings: SettingsWindowController(launchAtLogin: launchAtLogin, focusSettings: focus.settings))
    }

    public func applicationWillTerminate(_ notification: Notification) {
        server?.stop()
    }
}
