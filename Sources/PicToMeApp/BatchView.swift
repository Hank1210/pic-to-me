import AppKit
import ImageEngine
import RenameEngine
import SwiftUI

/// Batch-Modus: Liste der Bilder, darunter Größe, neue Namen, Format und Start.
struct BatchView: View {
    @Bindable var batch: BatchModel
    let customPresets: [SizePreset]
    /// `nil`, wenn kein anderes Bild geöffnet war.
    let backToImage: (() -> Void)?
    @State private var selection = Set<BatchItem.ID>()

    var body: some View {
        // Einmal je Durchlauf rechnen; alle Teile zeigen denselben Stand.
        let plan = batch.mode == .resize ? nil : batch.plan
        VStack(spacing: 0) {
            header
            Divider()
            List(selection: $selection) {
                ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                    BatchRow(item: item, output: item.preview.map { batch.outputSize(for: $0.size) },
                             entry: plan?.entries[index])
                }
                .onMove(perform: plan == nil || batch.isRunning ? nil : { batch.move(from: $0, to: $1) })
            }
            .contextMenu(forSelectionType: BatchItem.ID.self) { ids in
                Button(loc("Aus der Liste entfernen", "Remove from List")) { batch.remove(ids) }
                    .disabled(ids.isEmpty || batch.isRunning)
            }
            .onDeleteCommand { batch.remove(selection) }
            Divider()
            if batch.mode != .rename { sizeRow }
            if let plan {
                if batch.mode == .both { Divider() }
                RenamePanel(batch: batch, settings: batch.rename, plan: plan)
            }
            exportRow(plan)
        }
        .modifier(BatchUpdates(batch: batch))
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
            if let backToImage {
                Button(loc("Zurück zum Bild", "Back to Image"), action: backToImage)
                    .help(loc("Liste schließen und das vorher geöffnete Bild weiter bearbeiten",
                              "Close the list and continue with the image you opened before"))
                    .disabled(batch.isRunning)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var sizeRow: some View {
        HStack(spacing: 8) {
            Text(loc("Längere Seite:", "Longer side:")).foregroundStyle(.secondary)
            IntegerField(label: loc("Längere Seite", "Longer side"), value: batch.longerSide,
                        range: 1...ResizeSpec.maximumSide, width: 60) { batch.use(longerSide: $0) }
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

    private func exportRow(_ plan: RenamePlan?) -> some View {
        let count = batch.pendingCount(plan)
        return HStack(spacing: 12) {
            if batch.isRunning, batch.movesOriginals {
                // Umbenennen dauert nur Augenblicke und bleibt am Stück; abbrechen lässt es sich nicht.
                ProgressView().controlSize(.small)
                Spacer(minLength: 0)
            } else if batch.isRunning {
                ProgressView(value: Double(batch.completedInRun), total: Double(max(1, batch.totalInRun)))
                Text(loc("\(batch.completedInRun) von \(batch.totalInRun)", "\(batch.completedInRun) of \(batch.totalInRun)"))
                    .monospacedDigit()
                    .fixedSize()
                Button(loc("Abbrechen", "Cancel")) { batch.cancel() }.keyboardShortcut(.cancelAction)
            } else {
                if batch.mode == .rename {
                    destinationPicker
                } else {
                    FormatPicker(settings: batch.settings).labelsHidden().fixedSize()
                    if batch.settings.options.format.supportsQuality {
                        QualitySlider(settings: batch.settings).frame(width: 140)
                    }
                }
                if let plan { conflicts(plan) }
                if plan?.isExecutable != false { result }
                Spacer(minLength: 0)
                if plan == nil {
                    startButton(count).disabled(count == 0)
                } else {
                    startButton(count)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(count == 0 || batch.isInspecting || plan?.isExecutable == false)
                }
            }
        }
        .frame(minHeight: 24)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func startButton(_ count: Int) -> some View {
        Button(batch.startTitle(count)) {
            // Beendet die Eingabe, damit ⌘Z danach der Umbenennung gilt und nicht dem Text.
            NSApp.keyWindow?.makeFirstResponder(nil)
            batch.start()
        }
        .fixedSize()
        .buttonStyle(.borderedProminent)
        .help(batch.startHelp)
    }

    @ViewBuilder private var destinationPicker: some View {
        Picker(loc("Ziel", "Destination"), selection: Binding(get: { batch.rename.makesCopies },
                                                             set: { batch.use(makesCopies: $0) })) {
            Text(loc("Dateien umbenennen", "Rename the files")).tag(false)
            Text(loc("Als Kopie in Ordner", "Copy to folder")).tag(true)
        }
        .labelsHidden()
        .fixedSize()
        if batch.rename.makesCopies, let folder = batch.rename.copyFolder {
            Button { batch.chooseCopyFolder() } label: {
                Label { Text(verbatim: folder.lastPathComponent).lineLimit(1).truncationMode(.middle) }
                    icon: { Image(systemName: "folder") }
                    .frame(maxWidth: 140)
            }
            .help(folder.path)
        }
    }

    @ViewBuilder private func conflicts(_ plan: RenamePlan) -> some View {
        if plan.hasInvalidRegex {
            Text(loc("Ungültiger regulärer Ausdruck", "Invalid regular expression")).foregroundStyle(.red).lineLimit(1)
        } else if plan.issueCount > 0 {
            Text(plan.issueCount == 1 ? loc("1 Konflikt", "1 conflict")
                                      : loc("\(plan.issueCount) Konflikte", "\(plan.issueCount) conflicts"))
                .foregroundStyle(.red)
                .fixedSize()
        }
    }

    @ViewBuilder private var result: some View {
        let saved = batch.savedURLs
        if let count = batch.renamedCount, batch.movesOriginals {
            Label(loc("\(count) umbenannt", "\(count) renamed"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .fixedSize()
            Button(loc("Rückgängig", "Undo")) { Task { await batch.undoRename() } }
                .help(loc("Alle alten Namen wiederherstellen (⌘Z)", "Restore all old names (⌘Z)"))
        }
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

/// Was die Liste nebenbei braucht: Vorschaubilder, aktuelle Ordnerinhalte und Meldungen.
struct BatchUpdates: ViewModifier {
    let batch: BatchModel

    func body(content: Content) -> some View {
        content
            .task(id: batch.items.count) { await batch.loadPreviews() }
            // Ändert sich der Zielordner oder war die App im Hintergrund, können andere Namen belegt sein.
            .onChange(of: batch.settings.location) { batch.refreshListings() }
            .onChange(of: batch.settings.fixedFolder) { batch.refreshListings() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                if !batch.isRunning { batch.refreshListings() }
            }
            .alert(batch.message ?? "", isPresented: Binding(get: { batch.message != nil },
                                                            set: { if !$0 { batch.message = nil } })) {
                Button("OK") {}
            }
    }
}

/// Beschriftung der Hauptaktion.
extension BatchModel {
    func startTitle(_ count: Int) -> String {
        if count == 0 { return movesOriginals ? loc("Nichts zu ändern", "Nothing to Change") : loc("Fertig", "Done") }
        let images = imageCount(count)
        return switch mode {
        case .rename where movesOriginals: loc("\(images) umbenennen", "Rename \(images)")
        case .rename: loc("\(images) kopieren", "Copy \(images)")
        default: loc("\(images) speichern", "Save \(images)")
        }
    }

    var startHelp: String {
        switch mode {
        case .rename where movesOriginals:
            loc("Dateien umbenennen (⌘↩); mit ⌘Z zurücknehmen", "Rename the files (⌘↩); undo with ⌘Z")
        case .rename: loc("Umbenannte Kopien anlegen (⌘↩); die Originale bleiben unverändert",
                          "Create renamed copies (⌘↩); the originals stay unchanged")
        case .both: loc("Als Kopien mit neuem Namen speichern (⌘↩); die Originale bleiben unverändert",
                        "Save as copies with new names (⌘↩); the originals stay unchanged")
        case .resize: loc("Als Kopien speichern (⌘S); die Originale bleiben unverändert",
                          "Save as copies (⌘S); the originals stay unchanged")
        }
    }
}

/// „1 Bild“, „2 Bilder“.
func imageCount(_ count: Int) -> String {
    count == 1 ? loc("1 Bild", "1 image") : loc("\(count) Bilder", "\(count) images")
}

struct BatchRow: View {
    let item: BatchItem
    let output: PixelSize?
    /// Neuer Name; `nil`, wenn nur skaliert wird.
    let entry: RenameEntry?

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
                name
                if let issue = entry?.issue {
                    Text(issue.explanation).font(.caption).foregroundStyle(.red)
                } else if case .failed(let reason) = item.status {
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

    @ViewBuilder private var name: some View {
        let old = Text(verbatim: item.url.lastPathComponent)
        if let entry {
            HStack(spacing: 8) {
                old.foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                    .accessibilityLabel(loc("wird zu", "becomes"))
                Text(verbatim: entry.newName).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(entry.issue != nil ? AnyShapeStyle(.red)
                                     : entry.isChanged ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            old.lineLimit(1).truncationMode(.middle)
        }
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

/// Zahlenfeld. Übernimmt gültige Zahlen beim Tippen.
struct IntegerField: View {
    let label: String
    let value: Int?
    let range: ClosedRange<Int>
    let width: CGFloat
    let commit: (Int) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(label, text: $text)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: width)
            .focused($isFocused)
            .onSubmit { isFocused = false }
            .onAppear { text = formatted }
            .onChange(of: text) { _, new in
                if isFocused, let number = Int(new), number != value, range.contains(number) { commit(number) }
            }
            .onChange(of: value) { _, new in if Int(text) != new { text = formatted } }
            .onChange(of: isFocused) { _, focused in if !focused { text = formatted } }
    }

    private var formatted: String { value.map(String.init) ?? "" }
}
