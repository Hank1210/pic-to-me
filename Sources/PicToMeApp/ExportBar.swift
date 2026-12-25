import ImageEngine
import SwiftUI

/// Zweite Zeile der unteren Leiste: Format, Qualität, Dateigröße, Speichern.
struct ExportBar: View {
    let model: ImageModel
    @Bindable var settings: ExportSettings

    var body: some View {
        HStack(spacing: 12) {
            FormatPicker(settings: settings)
                .labelsHidden()
                .fixedSize()
            if settings.options.format.supportsQuality { QualitySlider(settings: settings).frame(width: 220) }

            Text(verbatim: sizeText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .help(loc("Voraussichtliche Dateigröße", "Expected file size"))

            Spacer(minLength: 0)

            Button(loc("Speichern unter …", "Save As…")) { Task { await model.saveAs() } }
                .help(loc("Ordner, Name und Format wählen (⇧⌘S)", "Choose folder, name and format (⇧⌘S)"))
            Button(loc("Speichern", "Save")) { Task { await model.saveCopy() } }
                .buttonStyle(.borderedProminent)
                .help(loc("Als Kopie speichern (⌘S); das Original bleibt unverändert",
                          "Save as a copy (⌘S); the original stays unchanged"))
        }
        .disabled(model.isSaving)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .task(id: model.exportKey) { await model.updateEstimate() }
    }

    private var sizeText: String {
        model.estimatedBytes.map { "~\(Int64($0).formatted(.byteCount(style: .file)))" } ?? "…"
    }
}

struct FormatPicker: View {
    @Bindable var settings: ExportSettings

    var body: some View {
        Picker(loc("Format:", "Format:"), selection: $settings.options.format) {
            ForEach(ExportFormat.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
        }
    }
}

struct QualitySlider: View {
    @Bindable var settings: ExportSettings

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $settings.options.quality, in: 0.1...1)
                .accessibilityLabel(loc("Qualität", "Quality"))
                .help(loc("Qualität", "Quality"))
            Text(verbatim: "\(Int((settings.options.quality * 100).rounded())) %")
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
        }
    }
}

/// Kurze Meldung nach dem Speichern.
struct SavedToast: View {
    let file: SavedFile
    let close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 1) {
                Text(loc("Gespeichert", "Saved")).fontWeight(.medium)
                Text(verbatim: file.url.lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Button(loc("Im Finder zeigen", "Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
                close()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        .frame(maxWidth: 420)
        .task(id: file) {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { close() }
        }
    }
}
