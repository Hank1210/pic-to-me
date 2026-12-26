import AppKit

/// Zugriff auf Ordner in der Sandbox. Die App darf nur Dateien lesen, die ihr gegeben wurden; zum Speichern daneben
/// braucht sie einmal die Freigabe des Ordners. Die merkt sie sich als Security-Scoped Bookmark.
@MainActor
final class FolderAccess {
    /// Fragt nach einem Ordner: Vorschlag und Erklärung hinein, gewählter Ordner oder `nil` heraus.
    typealias Ask = @MainActor (_ suggestion: URL?, _ message: String) -> URL?

    private static let key = "folderBookmarks"
    private let defaults: UserDefaults
    private let ask: Ask

    init(defaults: UserDefaults, ask: @escaping Ask = FolderAccess.askWithPanel) {
        self.defaults = defaults
        self.ask = ask
    }

    /// Lässt einen Ordner wählen und merkt sich die Freigabe.
    func choose(suggestion: URL?, message: String) -> URL? {
        guard let folder = ask(suggestion, message) else { return nil }
        remember(folder)
        return folder
    }

    /// Führt `body` mit Schreibzugriff auf `folder` aus. `false`, wenn die Freigabe fehlt.
    func perform(in folder: URL, _ body: () throws -> Void) rethrows -> Bool {
        guard let end = begin(folder) else { return false }
        defer { end() }
        try body()
        return true
    }

    /// Öffnet den Schreibzugriff, bis die zurückgegebene Funktion gerufen wird. `nil`, wenn die Freigabe fehlt.
    func begin(_ folder: URL) -> (() -> Void)? {
        if FileManager.default.isWritableFile(atPath: folder.path) { return {} }
        guard let root = rememberedRoot(for: folder), root.startAccessingSecurityScopedResource() else { return nil }
        return { root.stopAccessingSecurityScopedResource() }
    }

    /// Merkt sich einen Ordner, der gerade zugänglich ist, etwa weil er ins Fenster gezogen wurde.
    func keepAccess(to folder: URL) {
        if rememberedRoot(for: folder) == nil { remember(folder) }
    }

    /// `true`, wenn `root` der Ordner selbst oder ein übergeordneter ist; dessen Freigabe gilt auch darunter.
    static func covers(_ root: URL, _ folder: URL) -> Bool {
        let rootParts = root.resolvingSymlinksInPath().pathComponents
        return folder.resolvingSymlinksInPath().pathComponents.starts(with: rootParts)
    }

    private func remember(_ folder: URL) {
        guard let data = try? folder.bookmarkData(options: .withSecurityScope) else { return }
        var all = bookmarks
        all[folder.path] = data
        defaults.set(all, forKey: Self.key)
    }

    private var bookmarks: [String: Data] { defaults.dictionary(forKey: Self.key) as? [String: Data] ?? [:] }

    private func rememberedRoot(for folder: URL) -> URL? {
        for (path, data) in bookmarks where Self.covers(URL(fileURLWithPath: path), folder) {
            var isStale = false
            guard let root = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                      bookmarkDataIsStale: &isStale),
                  // Das Bookmark folgt einem verschobenen Ordner; dann passt es nicht mehr zu diesem Pfad.
                  Self.covers(root, folder) else { continue }
            if isStale, root.startAccessingSecurityScopedResource() {
                remember(root)
                root.stopAccessingSecurityScopedResource()
            }
            return root
        }
        return nil
    }

    static func askWithPanel(suggestion: URL?, message: String) -> URL? {
        // Bei einem Dienst ist noch der Finder vorn; der Dialog läge sonst dahinter.
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = suggestion
        panel.message = message
        panel.prompt = loc("Freigeben", "Allow")
        return panel.runModal() == .OK ? panel.url : nil
    }
}
