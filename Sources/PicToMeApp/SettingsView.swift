import ImageEngine
import SwiftUI

/// Einstellungen (⌘,).
struct SettingsView: View {
    let model: ImageModel
    @Bindable var settings: ExportSettings

    var body: some View {
        Form {
            Section(loc("Sprache", "Language")) {
                Picker(loc("Sprache der App:", "App language:"), selection: Binding(get: { model.language },
                                                                                  set: { model.language = $0 })) {
                    Text(loc("Wie das System", "Same as system")).tag(AppLanguage?.none)
                    ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.displayName).tag(Optional($0)) }
                }
                Text(loc("Fenster wechseln sofort, die Menüleiste nach einem Neustart der App.",
                         "Windows change right away, the menu bar after you restart the app."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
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
                TextField(loc("Zusatz beim Skalieren:", "Suffix when resizing:"), text: $settings.naming.resizedSuffix)
                TextField(loc("Zusatz beim Zuschneiden:", "Suffix when cropping:"), text: $settings.naming.croppedSuffix)
            } header: {
                Text(loc("Dateiname", "File name"))
            } footer: {
                Text(loc("{px} steht für die längere Seite. Beispiel: \(example)",
                         "{px} stands for the longer side. Example: \(example)"))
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
        // Beim Wechsel der Sprache alles neu aufbauen.
        .id(model.language)
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var example: String {
        settings.naming.fileName(for: loc("strand.jpg", "beach.jpg"), size: PixelSize(width: 1200, height: 800),
                                 isResized: true, isCropped: false, format: settings.options.format)
    }
}
