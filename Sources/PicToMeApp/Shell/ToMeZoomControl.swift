import SwiftUI

/// Zoom in der Statusleiste: kleiner, Stufe wählen, größer. Die Texte liefert die App in ihrer Sprache.
struct ToMeZoomControl: View {
    struct Texts {
        let zoom: String
        let zoomIn: String
        let zoomOut: String
        let fit: String
    }

    let zoom: ToMeZoom
    let texts: Texts

    var body: some View {
        HStack(spacing: 4) {
            Button { zoom.zoomOut() } label: { Label(texts.zoomOut, systemImage: "minus.magnifyingglass") }
                .help(texts.zoomOut)
                .disabled(zoom.isFitting)
            Menu {
                Button(texts.fit) { zoom.fit() }
                Divider()
                ForEach(ToMeZoom.steps.filter { $0 > zoom.fitLevel }, id: \.self) { step in
                    Button { zoom.use(step) } label: { Text(verbatim: Self.percent(step)) }
                }
            } label: {
                Text(verbatim: Self.percent(zoom.current)).monospacedDigit()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(minWidth: 48)
            .help(texts.zoom)
            .accessibilityLabel(texts.zoom)
            .accessibilityValue(Self.percent(zoom.current))
            Button { zoom.zoomIn() } label: { Label(texts.zoomIn, systemImage: "plus.magnifyingglass") }
                .help(texts.zoomIn)
                .disabled(!zoom.canZoomIn)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .fixedSize()
    }

    static func percent(_ level: Double) -> String { "\(Int((level * 100).rounded())) %" }
}
