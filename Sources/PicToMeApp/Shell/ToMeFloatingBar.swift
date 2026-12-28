import SwiftUI

/// Schwebende Leiste über der Arbeitsfläche für die wichtigste Einstellung der Aufgabe.
struct ToMeFloatingBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: ToMeTokens.spacing) { content }
            .padding(.horizontal, ToMeTokens.spacing * 1.5)
            .padding(.vertical, ToMeTokens.spacing)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .padding(.bottom, ToMeTokens.spacing * 1.5)
    }
}
