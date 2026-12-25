import ImageEngine
import SwiftUI

/// Batch-Modus: Liste der Bilder, darunter Größe, Format und Start.
struct BatchView: View {
    @Bindable var batch: BatchModel
    let customPresets: [SizePreset]
    let close: () -> Void
    @State private var selection = Set<BatchItem.ID>()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            List(batch.items, selection: $selection) { item in
                BatchRow(item: item, output: item.preview.map { batch.outputSize(for: $0.size) })
            }
            .contextMenu(forSelectionType: BatchItem.ID.self) { ids in
                Button(loc("Aus der Liste entfernen", "Remove from List")) { batch.remove(ids) }
                    .disabled(ids.isEmpty || batch.isRunning)
            }
            .onDeleteCommand { batch.remove(selection) }
            Divider()
            sizeRow
            exportRow
        }
        .task(id: batch.items.count) { await batch.loadPreviews() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(verbatim: imageCount(batch.items.count)).fontWeight(.medium)
            if batch.skippedCount > 0 {
                Text(loc("\(batch.skippedCount) übersprungen (kein unterstütztes Bild)",
                         "\(batch.skippedCount) skipped (not a supported image)"))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(loc("Liste schließen", "Close List"), action: close)
                .disabled(batch.isRunning)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var sizeRow: some View {
        HStack(spacing: 8) {
            Text(loc("Längere Seite:", "Longer side:")).foregroundStyle(.secondary)
            SideField(side: batch.longerSide) { batch.use(longerSide: $0) }
            Toggle(loc("Original", "Original"), isOn: Binding(get: { batch.longerSide == nil },
                                                             set: { if $0 { batch.use(longerSide: nil) } }))
                .toggleStyle(.button)
                .help(loc("Größe behalten und nur das Format ändern", "Keep the size and only change the format"))
            if batch.smallerCount > 0 {
                Text(batch.smallerCount == 1
                     ? loc("1 kleineres behält seine Größe", "1 smaller one keeps its size")
                     : loc("\(batch.smallerCount) kleinere behalten ihre Größe",
                           "\(batch.smallerCount) smaller ones keep their size"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            PresetButtons(selected: batch.longerSide) { batch.use(longerSide: $0) }
            if !customPresets.isEmpty {
                Menu {
                    ForEach(customPresets) { preset in
                        Button { batch.use(preset) } label: { Text(verbatim: preset.summary) }
                    }
                } label: {
                    Label(loc("Eigene Presets", "Custom presets"), systemImage: "star").labelStyle(.iconOnly)
                }
                .fixedSize()
            }
        }
        .disabled(batch.isRunning)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var exportRow: some View {
        HStack(spacing: 12) {
            if batch.isRunning {
                ProgressView(value: Double(batch.completedInRun), total: Double(max(1, batch.totalInRun)))
                Text(loc("\(batch.completedInRun) von \(batch.totalInRun)", "\(batch.completedInRun) of \(batch.totalInRun)"))
                    .monospacedDigit()
                    .fixedSize()
                Button(loc("Abbrechen", "Cancel")) { batch.cancel() }.keyboardShortcut(.cancelAction)
            } else {
                FormatPicker(settings: batch.settings).labelsHidden().fixedSize()
                if batch.settings.options.format.supportsQuality {
                    QualitySlider(settings: batch.settings).frame(width: 140)
                }
                result
                Spacer(minLength: 0)
                Button(saveTitle) { batch.start() }
                    .fixedSize()
                    .buttonStyle(.borderedProminent)
                    .help(loc("Als Kopien speichern (⌘S); die Originale bleiben unverändert",
                              "Save as copies (⌘S); the originals stay unchanged"))
                    .disabled(batch.pendingCount == 0)
            }
        }
        .frame(minHeight: 24)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var saveTitle: String {
        let count = batch.pendingCount
        return count == 0 ? loc("Fertig", "Done") : loc("\(imageCount(count)) speichern", "Save \(imageCount(count))")
    }

    @ViewBuilder private var result: some View {
        let saved = batch.savedURLs
        if batch.failedCount > 0 {
            Label(loc("\(batch.failedCount) fehlgeschlagen", "\(batch.failedCount) failed"),
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize()
        }
        if !saved.isEmpty {
            Label(loc("\(saved.count) gespeichert", "\(saved.count) saved"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .fixedSize()
            Button(loc("Im Finder zeigen", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(saved) }
        }
    }
}

/// „1 Bild“, „2 Bilder“.
func imageCount(_ count: Int) -> String {
    count == 1 ? loc("1 Bild", "1 image") : loc("\(count) Bilder", "\(count) images")
}

private struct BatchRow: View {
    let item: BatchItem
    let output: PixelSize?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumbnail = item.preview?.thumbnail {
                    Image(decorative: thumbnail, scale: 1).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "photo").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                if case .failed(let reason) = item.status {
                    Text(verbatim: reason).font(.caption).foregroundStyle(.orange).lineLimit(2)
                } else {
                    Text(verbatim: sizeText).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            status
        }
        .padding(.vertical, 2)
    }

    private var sizeText: String {
        guard let size = item.preview?.size, let output else { return " " }
        let original = "\(size.width) × \(size.height)"
        return output == size ? "\(original) px" : "\(original) → \(output.width) × \(output.height) px"
    }

    @ViewBuilder private var status: some View {
        switch item.status {
        case .waiting: EmptyView()
        case .working: ProgressView().controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                .accessibilityLabel(loc("Gespeichert", "Saved"))
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .accessibilityLabel(loc("Fehlgeschlagen", "Failed"))
        }
    }
}

/// Die festen Größen als Buttons; ein Klick auf die aktive wählt die Originalgröße.
struct PresetButtons: View {
    let selected: Int?
    let select: (Int?) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SizePreset.standardSides, id: \.self) { side in
                Toggle(isOn: Binding(get: { selected == side }, set: { select($0 ? side : nil) })) {
                    Text(verbatim: "\(side)").monospacedDigit()
                }
                .toggleStyle(.button)
                .help(loc("Längere Seite \(side) px; noch einmal klicken für Originalgröße",
                          "Longer side \(side) px; click again for original size"))
            }
        }
        .fixedSize()
    }
}

/// Eingabe der längeren Seite. Übernimmt gültige Zahlen beim Tippen.
private struct SideField: View {
    let side: Int?
    let commit: (Int) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(loc("Längere Seite", "Longer side"), text: $text)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 60)
            .focused($isFocused)
            .onSubmit { isFocused = false }
            .onAppear { text = formatted }
            .onChange(of: text) { _, new in
                if isFocused, let value = Int(new), value != side, (1...ResizeSpec.maximumSide).contains(value) {
                    commit(value)
                }
            }
            .onChange(of: side) { _, new in if Int(text) != new { text = formatted } }
            .onChange(of: isFocused) { _, focused in if !focused { text = formatted } }
    }

    private var formatted: String { side.map(String.init) ?? "" }
}
