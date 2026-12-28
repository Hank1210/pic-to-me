import AppKit
import RenameEngine
import SwiftUI

/// Regeln für die neuen Namen: Muster mit Platzhaltern, Ersetzen, Schreibweise und Reihenfolge.
struct RenamePanel: View {
    let batch: BatchModel
    @Bindable var settings: RenameSettings
    let plan: RenamePlan
    @FocusState private var isPatternFocused: Bool
    @State private var asksForTemplateName = false
    @State private var templateName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            patternRow
            placeholderRow
            searchRow
            optionRow
        }
        .disabled(batch.isRunning)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .alert(loc("Vorlage sichern", "Save Template"), isPresented: $asksForTemplateName) {
            TextField(loc("Name", "Name"), text: $templateName)
            Button(loc("Sichern", "Save")) {
                let name = templateName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { settings.saveTemplate(named: name) }
            }
            Button(loc("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(loc("Eine Vorlage mit demselben Namen wird ersetzt.", "A template with the same name is replaced."))
        }
    }

    private var patternRow: some View {
        HStack(spacing: 8) {
            Text(loc("Muster:", "Pattern:")).foregroundStyle(.secondary)
            TextField(loc("Muster", "Pattern"), text: $settings.rules.pattern)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($isPatternFocused)
            Menu(loc("Vorlagen", "Templates")) {
                ForEach(settings.templates) { template in
                    Button { settings.rules = template.rules } label: { Text(verbatim: template.name) }
                }
                if !settings.templates.isEmpty { Divider() }
                Button(loc("Als Vorlage sichern …", "Save as Template…")) {
                    templateName = ""
                    asksForTemplateName = true
                }
                if !settings.templates.isEmpty {
                    Menu(loc("Vorlage löschen", "Delete Template")) {
                        ForEach(settings.templates) { template in
                            Button { settings.delete(template) } label: { Text(verbatim: template.name) }
                        }
                    }
                }
                Divider()
                Button(loc("Regeln zurücksetzen", "Reset Rules")) { settings.rules = RenameRules() }
            }
            .fixedSize()
        }
    }

    private var placeholderRow: some View {
        HStack(spacing: 6) {
            ForEach(RenamePlaceholder.allCases, id: \.self) { placeholder in
                let token = loc(placeholder.german, placeholder.english)
                Button { insert(token) } label: { Text(verbatim: token) }
                    .help(placeholder.explanation)
            }
            Spacer(minLength: 8)
            Text(loc("Nr. ab", "No. from")).foregroundStyle(.secondary)
            IntegerField(label: loc("Erste Nummer", "First number"), value: settings.rules.firstNumber,
                        range: 0...999_999, width: 52) { settings.rules.firstNumber = $0 }
            Picker(loc("Stellen", "Digits"), selection: $settings.rules.digits) {
                ForEach(1...6, id: \.self) { count in
                    Text(verbatim: String(repeating: "0", count: count - 1) + "1").tag(count)
                }
            }
            .labelsHidden()
            .fixedSize()
            .help(loc("Stellen der Nummer", "Digits of the number"))
            Picker(loc("Datumsformat", "Date format"), selection: $settings.rules.dateFormat) {
                ForEach(Self.dateFormats(with: settings.rules.dateFormat), id: \.self) { Text(verbatim: Self.example($0)).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .help(loc("Format von {datum}: Aufnahmedatum, sonst Änderungsdatum",
                      "Format of {date}: capture date, otherwise modification date"))
        }
        .controlSize(.small)
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            TextField(loc("Suchen", "Find"), text: $settings.rules.search)
                .foregroundStyle(plan.hasInvalidRegex ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            TextField(loc("Ersetzen durch", "Replace with"), text: $settings.rules.replacement)
            Toggle(loc("Regulärer Ausdruck", "Regular expression"), isOn: $settings.rules.usesRegex).fixedSize()
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.small)
    }

    private var optionRow: some View {
        HStack(spacing: 8) {
            Picker(loc("Schreibweise", "Letter case"), selection: $settings.rules.letterCase) {
                Text(loc("Schreibweise: Original", "Case: original")).tag(RenameRules.LetterCase.original)
                Text(loc("klein", "lowercase")).tag(RenameRules.LetterCase.lower)
                Text(loc("GROSS", "UPPERCASE")).tag(RenameRules.LetterCase.upper)
            }
            .labelsHidden().fixedSize()
            Picker(loc("Leerzeichen", "Spaces"), selection: $settings.rules.spaces) {
                Text(loc("Leerzeichen behalten", "Keep spaces")).tag(RenameRules.Spaces.keep)
                Text(loc("Leerzeichen → -", "Spaces → -")).tag(RenameRules.Spaces.hyphen)
                Text(loc("Leerzeichen → _", "Spaces → _")).tag(RenameRules.Spaces.underscore)
            }
            .labelsHidden().fixedSize()
            Toggle(loc("ä → ae", "ä → ae"), isOn: $settings.rules.transliterates).fixedSize()
                .help(loc("Umlaute und Akzente umschreiben", "Replace umlauts and accents"))
            Toggle(loc("Endung klein", "Lowercase extension"), isOn: $settings.rules.lowercasesExtension).fixedSize()
            Toggle(loc("Doppelte: -2, -3 …", "Duplicates: -2, -3 …"), isOn: $settings.rules.numbersConflicts).fixedSize()
                .help(loc("Hängt bei Konflikten eine Nummer an, statt sie zu melden",
                          "Appends a number to conflicting names instead of reporting them"))
            Spacer(minLength: 0)
            Picker(loc("Reihenfolge", "Order"), selection: Binding(get: { settings.sort }, set: { batch.use($0) })) {
                Text(loc("Nach Name", "By name")).tag(RenameSort.name)
                Text(loc("Nach Aufnahmedatum", "By capture date")).tag(RenameSort.captureDate)
                Text(loc("Nach Änderungsdatum", "By modification date")).tag(RenameSort.modificationDate)
                Text(loc("Von Hand (ziehen)", "Manual (drag)")).tag(RenameSort.manual)
            }
            .labelsHidden().fixedSize()
            .help(loc("Reihenfolge der Nummern; Zeilen lassen sich auch ziehen",
                      "Order of the numbers; rows can also be dragged"))
        }
        .controlSize(.small)
    }

    /// Setzt den Platzhalter an der Schreibmarke ein, ohne aktives Feld ans Ende.
    private func insert(_ token: String) {
        if isPatternFocused, let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.insertText(token, replacementRange: editor.selectedRange())
        } else {
            settings.rules.pattern += token
        }
    }

    /// Enthält immer auch das gewählte Format, etwa aus einer älteren Vorlage.
    static func dateFormats(with current: String) -> [String] {
        let known = ["yyyy-MM-dd", "yyyyMMdd", "yyyy-MM", "yyyy", "dd.MM.yyyy", "yyyy-MM-dd_HH-mm", "yyyy-MM-dd_HH-mm-ss"]
        return known.contains(current) ? known : known + [current]
    }

    static func example(_ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12,
                                                     day: 26, hour: 14, minute: 30, second: 5).date ?? .now)
    }
}

extension RenamePlaceholder {
    var explanation: String {
        switch self {
        case .name: loc("Bisheriger Name", "Current name")
        case .number: loc("Fortlaufende Nummer", "Consecutive number")
        case .date: loc("Aufnahmedatum, sonst Änderungsdatum", "Capture date, otherwise modification date")
        case .width: loc("Breite in Pixeln", "Width in pixels")
        case .height: loc("Höhe in Pixeln", "Height in pixels")
        case .folder: loc("Name des Ordners", "Name of the folder")
        }
    }
}

extension RenameIssue {
    var explanation: String {
        switch self {
        case .empty: loc("Der Name ist leer", "The name is empty")
        case .hidden: loc("Beginnt mit einem Punkt und wäre unsichtbar", "Starts with a dot and would be hidden")
        case .tooLong: loc("Der Name ist zu lang", "The name is too long")
        case .duplicate: loc("Mehrere Bilder bekämen diesen Namen", "Several images would get this name")
        case .exists: loc("Diese Datei gibt es schon", "This file already exists")
        }
    }
}
