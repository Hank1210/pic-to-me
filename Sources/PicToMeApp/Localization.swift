import Foundation

/// Text in der Sprache des Systems: Deutsch, sonst Englisch. Gleiche Schreibweise wie `loc` in DocKit; hier eigen,
/// weil Version 1 keine externen Abhängigkeiten hat.
func loc(_ de: String, _ en: String) -> String {
    isGerman ? de : en
}

private let isGerman = (Locale.preferredLanguages.first ?? "").lowercased().hasPrefix("de")
