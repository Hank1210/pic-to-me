import ImageEngine
import SwiftUI
import ToMeKit

@main
struct PicToMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var family = ToMeFamily()

    var body: some Scene {
        Window(AppIdentity.name, id: "main") {
            MainView(model: delegate.model, shell: delegate.shell)
        }
        .defaultSize(delegate.shell.usesNewDesign ? ToMeTokens.defaultWindow : CGSize(width: 960, height: 680))
        .commands {
            CommandGroup(replacing: .newItem) { FileCommands(model: delegate.model) }
            CommandGroup(replacing: .undoRedo) { UndoCommands(model: delegate.model) }
            CommandGroup(replacing: .pasteboard) { PasteboardCommands(model: delegate.model) }
            CommandGroup(replacing: .sidebar) { ShellCommands(model: delegate.model, shell: delegate.shell) }
            CommandMenu(loc("Aufgabe", "Task")) { TaskCommands(model: delegate.model) }
            CommandMenu(loc("Bild", "Image")) { ImageCommands(model: delegate.model) }
            CommandMenu(loc("to-me-Familie", "to-me Family")) {
                ToMeFamilyMenu(family: family, learnMore: loc("Mehr erfahren", "Learn More"))
            }
        }

        Settings {
            SettingsView(model: delegate.model, settings: delegate.model.settings, shell: delegate.shell)
        }
    }
}

private struct FileCommands: View {
    let model: ImageModel

    var body: some View {
        Button(loc("Neu beginnen", "Start Over")) { model.startOver() }
            .keyboardShortcut("n")
            .disabled(!model.canStartOver)
        Button(loc("Öffnen …", "Open…")) { model.showOpenPanel() }.keyboardShortcut("o")
        Divider()
        Group {
            Button(model.batch == nil ? loc("Kopie speichern", "Save Copy") : loc("Alle speichern", "Save All")) {
                if let batch = model.batch { batch.start() } else { Task { await model.saveCopy() } }
            }
            .keyboardShortcut("s")
            // Umbenennen ändert die Originale und hat deshalb ein eigenes Kürzel (⌘Enter).
            .disabled(model.batch?.mode == .rename)
            Button(loc("Speichern unter …", "Save As…")) { Task { await model.saveAs() } }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(model.batch != nil)
        }
        .disabled((model.image == nil && model.batch == nil) || model.isSaving)
        Divider()
        Button(undoTitle) { Task { await model.undoLastRename() } }
            .disabled(model.renameHistory.last == nil || model.batch?.isRunning == true)
    }
}

private extension FileCommands {
    var undoTitle: String {
        guard let count = model.renameHistory.last?.moves.count else {
            return loc("Letzte Umbenennung zurücknehmen", "Undo Last Renaming")
        }
        return loc("Letzte Umbenennung zurücknehmen (\(imageCount(count)))", "Undo Last Renaming (\(imageCount(count)))")
    }
}

private struct ImageCommands: View {
    let model: ImageModel

    var body: some View {
        Group {
            Group {
                Button(loc("Nach links drehen", "Rotate Left")) { model.rotate(.left) }.keyboardShortcut("l")
                Button(loc("Nach rechts drehen", "Rotate Right")) { model.rotate(.right) }.keyboardShortcut("r")
            }
            .disabled(model.batch != nil)
            Divider()
            Button(loc("Originalgröße", "Original Size")) { use(nil) }.keyboardShortcut("0")
            ForEach(Array(SizePreset.standardSides.enumerated()), id: \.element) { index, side in
                Button { use(side) } label: { Text(verbatim: "\(side) px") }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
        .disabled(model.image == nil && model.batch == nil)
    }

    private func use(_ side: Int?) {
        if let batch = model.batch {
            batch.use(longerSide: side)
        } else if let side {
            model.usePreset(longerSide: side)
        } else {
            model.useOriginalSize()
        }
    }
}

private struct UndoCommands: View {
    let model: ImageModel

    var body: some View {
        Button(loc("Widerrufen", "Undo")) { undo() }
            .keyboardShortcut("z")
            .disabled(model.batch.map { !$0.canUndoRename && $0.mode == .resize } ?? !model.canUndo)
        Button(loc("Wiederholen", "Redo")) { model.redo() }
            .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo || model.batch != nil)
    }

    private func undo() {
        guard let batch = model.batch else { return model.undo() }
        // Im Batch-Modus gilt ⌘Z zuerst der Eingabe im Textfeld, dann der letzten Umbenennung.
        if let text = NSApp.keyWindow?.firstResponder as? NSText, let manager = text.undoManager, manager.canUndo {
            manager.undo()
        } else if batch.canUndoRename {
            Task { await batch.undoRename() }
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
            // Liegt nur ein Bild in der Ablage, ist auch bei aktivem Zahlenfeld das Bild gemeint.
            if NSApp.keyWindow?.firstResponder is NSText, NSPasteboard.general.string(forType: .string) != nil {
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
