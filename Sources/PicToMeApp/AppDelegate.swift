import AppKit
import ToMeKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ImageModel()
    let shell = ToMeShellState(recents: ToMeRecents(store: .system))
    /// `false`, wenn die App nur für einen Dienst gestartet wurde und das Fenster verborgen bleibt.
    private var showsWindow = true
    private var wasAskedToOpen = false
    private lazy var services = FinderServices(
        model: model, showWindow: { [unowned self] in showWindow() },
        becameIdle: { [unowned self] in if !showsWindow { NSApp.terminate(nil) } })

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Self.isServiceLaunch(NSAppleEventManager.shared().currentAppleEvent), !wasAskedToOpen {
            showsWindow = false
            mainWindow?.orderOut(nil)
        }
        NSApp.servicesProvider = services
    }

    /// Ob macOS die App nur für einen Dienst gestartet hat. `launchIsDefaultUserInfoKey` reicht dafür nicht: Es ist auch
    /// `false`, wenn die App zuvor im Hintergrund abgestürzt ist oder sofort beendet wurde; das Fenster bliebe verborgen.
    static func isServiceLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsServiceItem)
    }

    /// „Öffnen mit“ im Finder und Ziehen auf das Dock-Symbol.
    func application(_ application: NSApplication, open urls: [URL]) {
        wasAskedToOpen = true
        showWindow()
        Task { await model.open(urls) }
    }

    /// Klick auf das Dock-Symbol, während die App ohne Fenster arbeitet.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !showsWindow { showWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard services.isBusy else { return showsWindow }
        // Ein Dienst arbeitet noch; danach beendet `becameIdle` die App.
        showsWindow = false
        return false
    }

    private var mainWindow: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } }

    private func showWindow() {
        showsWindow = true
        NSApp.activate()
        mainWindow?.makeKeyAndOrderFront(nil)
    }
}
