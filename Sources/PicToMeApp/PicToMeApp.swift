import SwiftUI

@main
struct PicToMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window(AppIdentity.name, id: "main") {
            ContentView(model: delegate.model)
        }
        .defaultSize(width: 960, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(loc("Öffnen …", "Open…")) { delegate.model.showOpenPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .pasteboard) { PasteboardCommands(model: delegate.model) }
        }
    }
}

/// Ausschneiden, Kopieren und Einsetzen. In Textfeldern gilt ⌘V dem Text, sonst dem Bild.
private struct PasteboardCommands: View {
    let model: ImageModel

    var body: some View {
        Button(loc("Ausschneiden", "Cut")) { send(#selector(NSText.cut(_:))) }.keyboardShortcut("x")
        Button(loc("Kopieren", "Copy")) { send(#selector(NSText.copy(_:))) }.keyboardShortcut("c")
        Button(loc("Einsetzen", "Paste")) {
            if NSApp.keyWindow?.firstResponder is NSText {
                send(#selector(NSText.paste(_:)))
            } else {
                Task { await model.paste() }
            }
        }
        .keyboardShortcut("v")
        Button(loc("Alles auswählen", "Select All")) { send(#selector(NSText.selectAll(_:))) }.keyboardShortcut("a")
    }

    private func send(_ action: Selector) { NSApp.sendAction(action, to: nil, from: nil) }
}
