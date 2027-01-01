import ImageEngine
import RenameEngine
import SwiftUI
import ToMeKit

/// Rechte Spalte: alle Einstellungen der gewählten Aufgabe, in Abschnitten.
struct DesignInspector: View {
    let model: ImageModel
    let plan: RenamePlan?
    @State private var showsPresetSheet = false

    var body: some View {
        Form {
            if let batch = model.batch {
                Group {
                    if let plan { DesignRenameSections(batch: batch, settings: batch.rename, plan: plan) }
                    if batch.mode != .rename {
                        batchSize(batch)
                        DesignFormatSection(settings: batch.settings, estimate: nil)
                        DesignLocationSection(model: model, settings: batch.settings, saveAs: nil)
                    } else {
                        destination(batch)
                    }
                }
                .disabled(batch.isRunning)
            } else if model.image != nil {
                Group {
                    imageSize
                    DesignFormatSection(settings: model.settings, estimate: estimate)
                    DesignLocationSection(model: model, settings: model.settings) { Task { await model.saveAs() } }
                }
                .disabled(model.isSaving)
            } else {
                Text(loc("Öffne ein Bild, um die Einstellungen zu sehen.", "Open an image to see its settings."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsPresetSheet) { PresetSheet(model: model) }
    }

    private var estimate: String {
        model.estimatedBytes.map { "~\(Int64($0).formatted(.byteCount(style: .file)))" } ?? "…"
    }

    // MARK: Größe

    private var imageSize: some View {
        Section(loc("Größe", "Size")) {
            LabeledContent(loc("Breite", "Width")) {
                NumberField(loc("Breite", "Width"), suffix: "px", value: model.outputSize.map { Double($0.width) },
                            model: model) { model.setWidth(Int($0)) }
            }
            LabeledContent(loc("Höhe", "Height")) {
                NumberField(loc("Höhe", "Height"), suffix: "px", value: model.outputSize.map { Double($0.height) },
                            model: model) { model.setHeight(Int($0)) }
            }
            LabeledContent(loc("Prozent", "Percent")) {
                NumberField(loc("Prozent", "Percent"), suffix: "%", value: model.outputPercent, model: model) {
                    model.setPercent($0)
                }
            }
            Toggle(loc("Proportionen koppeln", "Lock proportions"),
                   isOn: Binding(get: { model.locksProportions },
                                 set: { if $0 != model.locksProportions { model.toggleProportions() } }))
            if model.isUpscaling {
                Label(ResizeBar.upscalingWarning, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            presets(selected: model.selectedSide) { side in
                if let side { model.usePreset(longerSide: side) } else { model.useOriginalSize() }
            }
            LabeledContent(loc("Eigene Presets", "Custom presets")) {
                CustomPresetMenu(model: model, showsTitle: false) { showsPresetSheet = true }
            }
        }
    }

    private func batchSize(_ batch: BatchModel) -> some View {
        Section(loc("Größe", "Size")) {
            LabeledContent(loc("Längere Seite", "Longer side")) {
                HStack(spacing: 4) {
                    IntegerField(label: loc("Längere Seite", "Longer side"), value: batch.longerSide,
                                 range: 1...ResizeSpec.maximumSide, width: 60) { batch.use(longerSide: $0) }
                    Text(verbatim: "px").foregroundStyle(.secondary)
                }
            }
            presets(selected: batch.longerSide) { batch.use(longerSide: $0) }
            Toggle(loc("Originalgröße behalten", "Keep original size"),
                   isOn: Binding(get: { batch.longerSide == nil },
                                 // Beim Ausschalten braucht es wieder eine Größe.
                                 set: { batch.use(longerSide: $0 ? nil : 1200) }))
                .help(loc("Größe behalten und nur das Format ändern", "Keep the size and only change the format"))
            if batch.smallerCount > 0 {
                Text(batch.smallerCount == 1
                     ? loc("1 kleineres behält seine Größe", "1 smaller one keeps its size")
                     : loc("\(batch.smallerCount) kleinere behalten ihre Größe",
                           "\(batch.smallerCount) smaller ones keep their size"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if !model.customPresets.isEmpty {
                LabeledContent(loc("Eigene Presets", "Custom presets")) {
                    Menu {
                        ForEach(model.customPresets) { preset in
                            Button { batch.use(preset) } label: { Text(verbatim: preset.summary) }
                        }
                    } label: {
                        Label(loc("Eigene Presets", "Custom presets"), systemImage: "star").labelStyle(.iconOnly)
                    }
                    .fixedSize()
                }
            }
        }
    }

    private func presets(selected: Int?, select: @escaping (Int?) -> Void) -> some View {
        ToMeChoiceGrid(values: SizePreset.standardSides, selected: selected, title: { "\($0)" }, help: { side in
            loc("Längere Seite \(side) px; noch einmal klicken für Originalgröße",
                "Longer side \(side) px; click again for original size")
        }, select: select)
    }

    // MARK: Ziel beim Umbenennen

    private func destination(_ batch: BatchModel) -> some View {
        Section(loc("Ziel", "Destination")) {
            Picker(loc("Ziel", "Destination"), selection: Binding(get: { batch.rename.makesCopies },
                                                                 set: { batch.use(makesCopies: $0) })) {
                Text(loc("Dateien umbenennen", "Rename the files")).tag(false)
                Text(loc("Als Kopie in Ordner", "Copy to folder")).tag(true)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            if batch.rename.makesCopies, let folder = batch.rename.copyFolder {
                DesignFolderRow(folder: folder) { batch.chooseCopyFolder() }
            }
        }
    }
}

struct DesignFormatSection: View {
    @Bindable var settings: ExportSettings
    /// Voraussichtliche Dateigröße; `nil`, wenn es keine gibt.
    let estimate: String?

    var body: some View {
        Section(loc("Format", "Format")) {
            Picker(loc("Format", "Format"), selection: $settings.options.format) {
                ForEach(ExportFormat.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
            }
            if settings.options.format.supportsQuality {
                VStack(alignment: .leading, spacing: 4) {
                    Text(loc("Qualität", "Quality"))
                    // Sonst hält das Formular links vom Regler Platz für eine Beschriftung frei.
                    QualitySlider(settings: settings).labelsHidden()
                }
            }
            if let estimate {
                LabeledContent(loc("Dateigröße", "File size")) { Text(verbatim: estimate).monospacedDigit() }
                    .help(loc("Voraussichtliche Dateigröße", "Expected file size"))
            }
            Toggle(loc("Metadaten entfernen", "Remove metadata"), isOn: $settings.options.removesMetadata)
                .help(loc("Metadaten entfernen (EXIF, GPS)", "Remove metadata (EXIF, GPS)"))
        }
    }
}

struct DesignLocationSection: View {
    let model: ImageModel
    @Bindable var settings: ExportSettings
    let saveAs: (() -> Void)?

    var body: some View {
        Section(loc("Speicherort", "Save location")) {
            Picker(loc("Speicherort", "Save location"), selection: $settings.location) {
                Text(loc("Neben dem Original", "Next to the original")).tag(SaveLocation.besideOriginal)
                Text(loc("In einem festen Ordner", "In a fixed folder")).tag(SaveLocation.fixedFolder)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            if settings.location == .fixedFolder {
                DesignFolderRow(folder: settings.fixedFolder) { model.saver.chooseFixedFolder() }
            }
            if let saveAs {
                Button(loc("Speichern unter …", "Save As…"), action: saveAs)
                    .help(loc("Ordner, Name und Format wählen (⇧⌘S)", "Choose folder, name and format (⇧⌘S)"))
            }
        }
    }
}

struct DesignFolderRow: View {
    let folder: URL?
    let choose: () -> Void

    var body: some View {
        HStack {
            Label { Text(verbatim: folder?.lastPathComponent ?? loc("Nicht gewählt", "Not chosen")) }
                icon: { Image(systemName: "folder") }
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(folder?.path ?? "")
            Spacer(minLength: 8)
            Button(loc("Wählen …", "Choose…"), action: choose)
        }
    }
}
