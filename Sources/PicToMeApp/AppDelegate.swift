import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor let model = ImageModel()

    /// „Öffnen mit“ im Finder und Ziehen auf das Dock-Symbol.
    @MainActor
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { await model.open(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
