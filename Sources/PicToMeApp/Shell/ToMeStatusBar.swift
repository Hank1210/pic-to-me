import SwiftUI

/// Leiste am unteren Rand: links Angaben zur Datei, rechts das Abzeichen.
struct ToMeStatusBar<Content: View>: View {
    let badge: ToMeBadge
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: ToMeTokens.spacing) {
            content
            Spacer(minLength: ToMeTokens.spacing)
            Label { Text(verbatim: badge.title) } icon: { Image(systemName: badge.symbol) }
                .help(badge.help)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, ToMeTokens.spacing * 1.5)
        .frame(maxWidth: .infinity)
        .frame(height: ToMeTokens.statusBarHeight)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Zeigt, wo gearbeitet wird, etwa „Lokal“. Die Texte liefert die App in ihrer Sprache.
struct ToMeBadge {
    let title: String
    let symbol: String
    let help: String
}
