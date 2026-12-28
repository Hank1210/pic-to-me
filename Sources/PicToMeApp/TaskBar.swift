import SwiftUI

/// Was man mit den Bildern vorhat. Steht immer oben im Fenster, auch bevor ein Bild geöffnet ist.
enum ImageTask: CaseIterable, Identifiable {
    case crop, resize, rename, both

    var id: Self { self }

    init(_ mode: BatchMode) {
        self = switch mode {
        case .resize: .resize
        case .rename: .rename
        case .both: .both
        }
    }

    /// `nil` beim Zuschneiden; das geht nur mit einem einzelnen Bild.
    var batchMode: BatchMode? {
        switch self {
        case .crop: nil
        case .resize: .resize
        case .rename: .rename
        case .both: .both
        }
    }

    var title: String {
        switch self {
        case .crop: loc("Zuschneiden", "Crop")
        case .resize: loc("Skalieren", "Resize")
        case .rename: loc("Umbenennen", "Rename")
        case .both: loc("Skalieren + Umbenennen", "Resize + Rename")
        }
    }

    /// Kurzform für die Toolbar; der volle Name steht im Hinweis und im Menü.
    var shortTitle: String { self == .both ? loc("Beides", "Both") : title }

    var symbol: String {
        switch self {
        case .crop: "crop"
        case .resize: "arrow.up.left.and.arrow.down.right"
        case .rename: "pencil"
        case .both: "square.on.square"
        }
    }

    var help: String {
        switch self {
        case .crop: loc("Ein Bild zuschneiden, drehen und skalieren", "Crop, rotate and resize one image")
        case .resize: loc("Ein oder viele Bilder auf eine Größe bringen", "Resize one or many images")
        case .rename: loc("Ein oder viele Bilder nach einem Muster umbenennen (⇧⌘R)",
                          "Rename one or many images with a pattern (⇧⌘R)")
        case .both: loc("Kopien in neuer Größe und mit neuem Namen speichern", "Save copies with a new size and a new name")
        }
    }
}

/// Oberste Leiste: neu beginnen, Aufgabe wählen, Einstellungen.
struct TaskBar: View {
    let model: ImageModel

    var body: some View {
        HStack(spacing: 6) {
            Button { model.startOver() } label: {
                Label(loc("Neu beginnen", "Start Over"), systemImage: "xmark.circle")
            }
            .help(loc("Bild oder Liste schließen und neu beginnen (⌘N); die Dateien bleiben unverändert",
                      "Close the image or list and start over (⌘N); the files stay unchanged"))
            .disabled(!model.canStartOver)
            Spacer(minLength: 12)
            ForEach(ImageTask.allCases) { task in
                Toggle(isOn: Binding(get: { model.task == task }, set: { _ in Task { await model.use(task) } })) {
                    Label(task.title, systemImage: task.symbol)
                }
                .toggleStyle(.button)
                .help(model.reasonAgainst(task) ?? task.help)
                .disabled(!model.canUse(task))
            }
            Divider().frame(height: 16).padding(.horizontal, 4)
            // Dasselbe Fenster wie ⌘, und der Eintrag im App-Menü.
            SettingsLink { Label(loc("Einstellungen", "Settings"), systemImage: "gearshape") }
                .help(loc("Sprache, Format, Dateinamen und Speicherort (⌘,)",
                          "Language, format, file names and save location (⌘,)"))
        }
        .labelStyle(.titleAndIcon)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// Dieselben Aufgaben in der Menüleiste.
struct TaskCommands: View {
    let model: ImageModel

    var body: some View {
        ForEach(ImageTask.allCases) { task in
            Toggle(task.title, isOn: Binding(get: { model.task == task }, set: { _ in Task { await model.use(task) } }))
                .keyboardShortcut(task == .rename ? KeyboardShortcut("r", modifiers: [.command, .shift]) : nil)
                .disabled(!model.canUse(task))
        }
    }
}
