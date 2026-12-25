import ImageEngine
import SwiftUI

/// Untere Leiste: Zielgröße als Zahl, Prozent oder Preset.
struct ResizeBar: View {
    let model: ImageModel
    @State private var showsPresetSheet = false

    var body: some View {
        HStack(spacing: 8) {
            NumberField(loc("Breite", "Width"), prefix: loc("B", "W"), value: model.outputSize.map { Double($0.width) },
                        model: model) { model.setWidth(Int($0)) }
            Text(verbatim: "×").foregroundStyle(.secondary)
            NumberField(loc("Höhe", "Height"), prefix: "H", value: model.outputSize.map { Double($0.height) },
                        model: model) { model.setHeight(Int($0)) }
            lockButton
            NumberField(loc("Prozent", "Percent"), suffix: "%", width: 48, value: model.outputPercent, model: model) {
                model.setPercent($0)
            }

            if model.isUpscaling {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(upscalingWarning)
                    .accessibilityLabel(upscalingWarning)
            }

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                ForEach(SizePreset.standardSides, id: \.self) { side in
                    Toggle(isOn: Binding(get: { model.resize == .longerSide(side) },
                                         set: { $0 ? model.usePreset(longerSide: side) : model.useOriginalSize() })) {
                        Text(verbatim: "\(side)").monospacedDigit()
                    }
                    .toggleStyle(.button)
                    .help(loc("Längere Seite \(side) px; noch einmal klicken für Originalgröße",
                              "Longer side \(side) px; click again for original size"))
                }
            }
            .fixedSize()
            presetMenu
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .sheet(isPresented: $showsPresetSheet) { PresetSheet(model: model) }
    }

    private var upscalingWarning: String {
        loc("Größer als das Original: Das Bild wird unscharf.", "Larger than the original: the image will look soft.")
    }

    private var lockButton: some View {
        let title = model.locksProportions
            ? loc("Proportionen gekoppelt; klicken zum Entkoppeln", "Proportions locked; click to unlock")
            : loc("Proportionen entkoppelt; klicken zum Koppeln", "Proportions unlocked; click to lock")
        return Button { model.toggleProportions() } label: {
            Label(title, systemImage: model.locksProportions ? "lock.fill" : "lock.open")
                .labelStyle(.iconOnly)
                .frame(width: 16)
        }
        .buttonStyle(.borderless)
        .help(title)
    }

    private var presetMenu: some View {
        Menu {
            ForEach(model.customPresets) { preset in
                Button { model.use(preset) } label: { Text(verbatim: describe(preset)) }
            }
            if !model.customPresets.isEmpty { Divider() }
            Button(loc("Eigenes Preset anlegen …", "New Preset…")) { showsPresetSheet = true }
            if !model.customPresets.isEmpty {
                Menu(loc("Preset löschen", "Delete Preset")) {
                    ForEach(model.customPresets) { preset in
                        Button { model.delete(preset) } label: { Text(verbatim: preset.name) }
                    }
                }
            }
        } label: {
            Label(loc("Eigene Presets", "Custom presets"), systemImage: "star").labelStyle(.iconOnly)
        }
        .fixedSize()
        .help(loc("Eigene Presets", "Custom presets"))
    }

    private func describe(_ preset: SizePreset) -> String {
        let quality = preset.format.supportsQuality ? " \(Int((preset.quality * 100).rounded())) %" : ""
        return "\(preset.name) – \(preset.longerSide) px, \(preset.format.label)\(quality)"
    }
}

extension ExportFormat {
    var label: String { self == .jpeg ? "JPG" : rawValue.uppercased() }
}

/// Zahlenfeld, das jede gültige Eingabe sofort übernimmt. Enter beendet die Eingabe, Esc verwirft sie.
private struct NumberField: View {
    let title: String
    let prefix: String?
    let suffix: String?
    let width: CGFloat
    let value: Double?
    let model: ImageModel
    let commit: (Double) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    init(_ title: String, prefix: String? = nil, suffix: String? = nil, width: CGFloat = 60, value: Double?,
         model: ImageModel, commit: @escaping (Double) -> Void) {
        self.title = title
        self.prefix = prefix
        self.suffix = suffix
        self.width = width
        self.value = value
        self.model = model
        self.commit = commit
    }

    var body: some View {
        HStack(spacing: 4) {
            if let prefix { Text(verbatim: prefix).foregroundStyle(.secondary).fixedSize() }
            TextField(title, text: $text)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: width)
                .focused($isFocused)
                .onSubmit { isFocused = false }
                .onExitCommand {
                    model.cancelFieldEdit()
                    isFocused = false
                }
                .help(title)
            if let suffix { Text(verbatim: suffix).foregroundStyle(.secondary) }
        }
        .onAppear { text = formatted }
        .onChange(of: isFocused) { _, focused in
            if focused { model.beginFieldEdit() } else {
                model.endFieldEdit()
                text = formatted
            }
        }
        .onChange(of: text) { _, new in
            // Nur echte Eingaben: Der eigene Wert, neu formatiert, darf nichts ändern.
            guard isFocused, new != formatted, let number = Self.parse(new) else { return }
            commit(number)
        }
        .onChange(of: formatted) { _, new in
            // Beim Tippen bleibt der Text stehen; kommt der neue Wert von anderswo (Preset, Rückgängig), folgt er.
            if !isFocused || Self.format(Self.parse(text)) != new { text = new }
        }
    }

    private var formatted: String { Self.format(value) }

    private static func format(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) ?? ""
    }

    static func parse(_ text: String) -> Double? {
        let number = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        guard let number, number >= 1, number <= Double(ResizeSpec.maximumSide) else { return nil }
        return number
    }
}

/// Legt ein eigenes Preset an, ausgehend von der aktuellen Zielgröße.
private struct PresetSheet: View {
    let model: ImageModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var side = ""
    @State private var format = ExportFormat.jpeg
    @State private var quality = 0.85

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var sideValue: Int? { Int(side).flatMap { (1...ResizeSpec.maximumSide).contains($0) ? $0 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(loc("Eigenes Preset", "Custom Preset")).font(.headline)
            Form {
                TextField(loc("Name:", "Name:"), text: $name)
                TextField(loc("Längere Seite (px):", "Longer side (px):"), text: $side)
                Picker(loc("Format:", "Format:"), selection: $format) {
                    ForEach(ExportFormat.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
                }
                if format.supportsQuality {
                    Slider(value: $quality, in: 0.1...1) {
                        Text(loc("Qualität: \(Int((quality * 100).rounded())) %",
                                 "Quality: \(Int((quality * 100).rounded())) %")).monospacedDigit()
                    }
                }
            }
            if model.customPresets.contains(where: { $0.name == trimmedName }) {
                Text(loc("Das vorhandene Preset mit diesem Namen wird ersetzt.",
                         "The existing preset with this name will be replaced."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(loc("Abbrechen", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(loc("Speichern", "Save")) {
                    guard let sideValue else { return }
                    let preset = SizePreset(name: trimmedName, longerSide: sideValue, format: format, quality: quality)
                    model.save(preset)
                    model.use(preset)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty || sideValue == nil)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            side = model.outputSize.map { String($0.longerSide) } ?? ""
            format = model.settings.options.format
            quality = model.settings.options.quality
        }
    }
}
