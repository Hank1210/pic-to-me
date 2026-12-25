import SwiftUI

/// Platzhalter, bis das Laden von Bildern gebaut ist.
struct ContentView: View {
    var body: some View {
        ContentUnavailableView {
            Label(AppIdentity.name, systemImage: "photo")
        } description: {
            Text(loc("Bilder laden folgt im nächsten Schritt.", "Loading images comes in the next step."))
        }
        .frame(minWidth: 640, minHeight: 440)
    }
}
