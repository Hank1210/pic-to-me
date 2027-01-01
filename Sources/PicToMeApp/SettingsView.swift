import ImageEngine
import SwiftUI
import ToMeKit

/// Einstellungen (⌘,).
struct SettingsView: View {
    let model: ImageModel
    @Bindable var settings: ExportSettings
    @Bindable var shell: ToMeShellState
    @State var tab = Tab.general

    enum Tab: CaseIterable {
        case general, saving

        /// Feste Höhe, in die alle Optionen in beiden Sprachen passen. Folgt sie dem Inhalt, behält das Fenster beim
        /// Wechsel manchmal die Höhe des vorigen Reiters und schneidet ab.
        var height: CGFloat {
            switch self {
            case .general: 180
            case .saving: 650
            }
        }
    }

    var body: some View {
        Group {
            if shell.usesNewDesign { tabs } else { form { general; saving } }
        }
        // Beim Wechsel der Sprache alles neu aufbauen.
        .id(model.language)
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            page(.general) { general }.tabItem { Label(loc("Allgemein", "General"), systemImage: "gearshape") }
            page(.saving) { saving }.tabItem { Label(loc("Speichern", "Saving"), systemImage: "square.and.arrow.down") }
        }
    }

    private func page(_ tab: Tab, @ViewBuilder _ content: () -> some View) -> some View {
        Form(content: content).formStyle(.grouped).frame(width: 480, height: tab.height).tag(tab)
    }

    private func form(@ViewBuilder _ content: () -> some View) -> some View {
        Form(content: content)
            .formStyle(.grouped)
            .frame(width: 480)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Im neuen Design mit dem Wortlaut, den alle to-me-Apps verwenden.
    private var systemLanguage: String {
        shell.usesNewDesign ? loc("Wie System (Standard)", "Same as system (default)")
                            : loc("Wie das System", "Same as system")
    }

    private var general: some View {
        // Im Reiter steht der Name schon oben.
        Section(shell.usesNewDesign ? "" : loc("Allgemein", "General")) {
            Picker(loc("Sprache der App:", "App language:"), selection: Binding(get: { model.language },
                                                                              set: { model.language = $0 })) {
                Text(systemLanguage).tag(AppLanguage?.none)
                ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.displayName).tag(Optional($0)) }
            }
            Text(loc("Fenster wechseln sofort, die Menüleiste nach einem Neustart der App.",
                     "Windows change right away, the menu bar after you restart the app."))
                .font(.callout)
                .foregroundStyle(.secondary)
            Toggle(loc("Neues Design", "New design"), isOn: $shell.usesNewDesign)
        }
    }

    @ViewBuilder private var saving: some View {
        Section(loc("Format", "Format")) {
            FormatPicker(settings: settings)
            if settings.options.format.supportsQuality {
                LabeledContent(loc("Qualität:", "Quality:")) { QualitySlider(settings: settings) }
            }
            Toggle(loc("Metadaten entfernen (EXIF, GPS)", "Remove metadata (EXIF, GPS)"),
                   isOn: $settings.options.removesMetadata)
            Toggle(loc("Farben in sRGB umwandeln", "Convert colors to sRGB"),
                   isOn: $settings.options.convertsToSRGB)
        }
        Section {
            Toggle(loc("Zusatz beim Skalieren", "Suffix when resizing"), isOn: $settings.naming.usesResizedSuffix)
            if settings.naming.usesResizedSuffix {
                TextField(loc("Text:", "Text:"), text: $settings.naming.resizedSuffix)
            }
            Toggle(loc("Zusatz beim Zuschneiden", "Suffix when cropping"), isOn: $settings.naming.usesCroppedSuffix)
            if settings.naming.usesCroppedSuffix {
                TextField(loc("Text:", "Text:"), text: $settings.naming.croppedSuffix)
            }
        } header: {
            Text(loc("Dateiname", "File name"))
        } footer: {
            Text(nameHint)
                .foregroundStyle(.secondary)
        }
        Section(loc("Speicherort", "Save location")) {
            Picker(loc("Kopien speichern:", "Save copies:"), selection: $settings.location) {
                Text(loc("Neben dem Original", "Next to the original")).tag(SaveLocation.besideOriginal)
                Text(loc("In einem festen Ordner", "In a fixed folder")).tag(SaveLocation.fixedFolder)
            }
            LabeledContent(loc("Fester Ordner:", "Fixed folder:")) {
                HStack {
                    Text(verbatim: settings.fixedFolder?.lastPathComponent
                         ?? loc("Nicht gewählt", "Not chosen"))
                        .foregroundStyle(.secondary)
                        .lineLimit(shell.usesNewDesign ? 1 : nil)
                        .truncationMode(.middle)
                        .help(settings.fixedFolder?.path ?? "")
                    Button(loc("Wählen …", "Choose…")) { model.saver.chooseFixedFolder() }
                }
            }
            Text(loc("Eingefügte Bilder landen immer im festen Ordner.",
                     "Pasted images are always saved in the fixed folder."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var nameHint: String {
        let naming = settings.naming
        let placeholder = naming.usesResizedSuffix
            ? loc("{px} steht für die längere Seite. Beispiel: \(example)",
                  "{px} stands for the longer side. Example: \(example)")
            : ""
        // Ohne Zusatz heißt die Kopie wie das Original; überschrieben wird es trotzdem nie.
        let number = naming.usesResizedSuffix && naming.usesCroppedSuffix
            ? ""
            : loc("Ohne Zusatz behält die Kopie den Namen. Gibt es ihn im Ordner schon, wird eine Nummer angehängt, z. B. strand-2.jpg.",
                  "Without a suffix, the copy keeps the name. If it already exists in the folder, a number is added, e.g. beach-2.jpg.")
        return [placeholder, number].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private var example: String {
        settings.naming.fileName(for: loc("strand.jpg", "beach.jpg"), size: PixelSize(width: 1200, height: 800),
                                 isResized: true, isCropped: false, format: settings.options.format)
    }
}
