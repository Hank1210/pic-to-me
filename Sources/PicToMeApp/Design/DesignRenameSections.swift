import AppKit
import RenameEngine
import SwiftUI

/// Regeln fürs Umbenennen im Inspektor. Dieselben Einstellungen wie `RenamePanel`.
struct DesignRenameSections: View {
    let batch: BatchModel
    @Bindable var settings: RenameSettings
    let plan: RenamePlan
    @FocusState private var isPatternFocused: Bool
    @State private var asksForTemplateName = false
    @State private var templateName = ""

    var body: some View {
        name
        numbers
        replace
        spelling
    }

    private var name: some View {
        Section {
            TextField(loc("Muster", "Pattern"), text: $settings.rules.pattern)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($isPatternFocused)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                let all = RenamePlaceholder.allCases
                ForEach(Array(stride(from: 0, to: all.count, by: 3)), id: \.self) { start in
                    GridRow {
                        ForEach(all[start..<min(start + 3, all.count)], id: \.self) { placeholder in
                            // Ohne Klammern: Der Knopf nennt, was er einfügt.
                            let token = loc(placeholder.german, placeholder.english)
                            Button { insert(token) } label: {
                                Text(verbatim: token.trimmingCharacters(in: CharacterSet(charactersIn: "{}")))
                                    .frame(maxWidth: .infinity)
                            }
                            .help(placeholder.explanation)
                        }
                    }
                }
            }
        } header: {
            HStack {
                Text(loc("Name", "Name"))
                Spacer()
                templates
            }
        }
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

    private var templates: some View {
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
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private var numbers: some View {
        Section(loc("Nummer und Datum", "Number and Date")) {
            LabeledContent(loc("Beginnt bei", "Starts at")) {
                IntegerField(label: loc("Erste Nummer", "First number"), value: settings.rules.firstNumber,
                             range: 0...999_999, width: 60) { settings.rules.firstNumber = $0 }
            }
            Picker(loc("Stellen", "Digits"), selection: $settings.rules.digits) {
                ForEach(1...6, id: \.self) { count in
                    Text(verbatim: String(repeating: "0", count: count - 1) + "1").tag(count)
                }
            }
            Picker(loc("Datum", "Date"), selection: $settings.rules.dateFormat) {
                ForEach(RenamePanel.dateFormats(with: settings.rules.dateFormat), id: \.self) {
                    Text(verbatim: RenamePanel.example($0)).tag($0)
                }
            }
            .help(loc("Format von {datum}: Aufnahmedatum, sonst Änderungsdatum",
                      "Format of {date}: capture date, otherwise modification date"))
            Picker(loc("Sortiert", "Sorted"), selection: Binding(get: { settings.sort }, set: { batch.use($0) })) {
                Text(loc("Nach Name", "By name")).tag(RenameSort.name)
                Text(loc("Nach Aufnahme", "By capture date")).tag(RenameSort.captureDate)
                Text(loc("Nach Änderung", "By modification")).tag(RenameSort.modificationDate)
                Text(loc("Von Hand", "Manually")).tag(RenameSort.manual)
            }
            .help(loc("Reihenfolge der Nummern; Zeilen lassen sich auch ziehen",
                      "Order of the numbers; rows can also be dragged"))
        }
    }

    private var replace: some View {
        Section(loc("Suchen und ersetzen", "Find and Replace")) {
            TextField(loc("Suchen", "Find"), text: $settings.rules.search, prompt: Text(loc("Suchen", "Find")))
                .foregroundStyle(plan.hasInvalidRegex ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
            TextField(loc("Ersetzen durch", "Replace with"), text: $settings.rules.replacement,
                      prompt: Text(loc("Ersetzen durch", "Replace with")))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
            Toggle(loc("Regulärer Ausdruck", "Regular expression"), isOn: $settings.rules.usesRegex)
        }
    }

    private var spelling: some View {
        Section(loc("Schreibweise", "Spelling")) {
            Picker(loc("Buchstaben", "Letters"), selection: $settings.rules.letterCase) {
                Text(loc("Original", "Original")).tag(RenameRules.LetterCase.original)
                Text(loc("klein", "lowercase")).tag(RenameRules.LetterCase.lower)
                Text(loc("GROSS", "UPPERCASE")).tag(RenameRules.LetterCase.upper)
            }
            Picker(loc("Leerzeichen", "Spaces"), selection: $settings.rules.spaces) {
                Text(loc("Behalten", "Keep")).tag(RenameRules.Spaces.keep)
                Text(loc("Als „-“", "As “-”")).tag(RenameRules.Spaces.hyphen)
                Text(loc("Als „_“", "As “_”")).tag(RenameRules.Spaces.underscore)
            }
            Toggle(loc("Umlaute umschreiben", "Replace umlauts"), isOn: $settings.rules.transliterates)
                .help(loc("Umlaute und Akzente umschreiben, z. B. ä → ae", "Replace umlauts and accents, e.g. ä → ae"))
            Toggle(loc("Endung klein", "Lowercase extension"), isOn: $settings.rules.lowercasesExtension)
            Toggle(loc("Doppelte nummerieren", "Number duplicates"), isOn: $settings.rules.numbersConflicts)
                .help(loc("Hängt bei Konflikten eine Nummer an, statt sie zu melden",
                          "Appends a number to conflicting names instead of reporting them"))
        }
    }

    /// Setzt den Platzhalter an der Schreibmarke ein, ohne aktives Feld ans Ende.
    private func insert(_ token: String) {
        if isPatternFocused, let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.insertText(token, replacementRange: editor.selectedRange())
        } else {
            settings.rules.pattern += token
        }
    }
}
