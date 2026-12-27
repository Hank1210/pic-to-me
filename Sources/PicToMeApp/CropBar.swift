import ImageEngine
import SwiftUI

/// Obere Leiste: Seitenverhältnis, Ausrichtung, Drehen, Übernehmen.
struct CropBar: View {
    let model: ImageModel

    var body: some View {
        HStack(spacing: 12) {
            Picker(loc("Seitenverhältnis", "Aspect ratio"),
                   selection: Binding(get: { model.ratio }, set: { model.select($0) })) {
                ForEach(AspectRatio.allCases, id: \.self) { ratio in
                    Text(verbatim: ratio == .free ? loc("Frei", "Free") : ratio.rawValue).tag(ratio)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            button(loc("Zwischen Hoch- und Querformat wechseln", "Switch between portrait and landscape"),
                   model.orientation == .portrait ? "rectangle.portrait" : "rectangle") { model.toggleOrientation() }
                .disabled(!model.canToggleOrientation)

            Spacer(minLength: 0)

            button(loc("Nach links drehen (⌘L)", "Rotate left (⌘L)"), "rotate.left") { model.rotate(.left) }
            button(loc("Nach rechts drehen (⌘R)", "Rotate right (⌘R)"), "rotate.right") { model.rotate(.right) }

            Button(loc("Zurücksetzen", "Reset")) { model.resetCrop() }
                .keyboardShortcut(model.isEditingField ? nil : .cancelAction)
                .help(model.resetRestoresImage
                      ? loc("Zuschnitt aufheben und das ganze Bild zeigen (Esc)",
                            "Remove the crop and show the whole image (Esc)")
                      : loc("Rahmen zurücksetzen (Esc)", "Reset the frame (Esc)"))
                .disabled(!model.canResetCrop)
            Button(loc("Zuschneiden", "Crop")) { model.applyCrop() }
                .keyboardShortcut(model.isEditingField ? nil : .defaultAction)
                .help(loc("Zuschnitt übernehmen (Enter)", "Apply the crop (Enter)"))
                .disabled(!model.canCrop)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).labelStyle(.iconOnly) }
            .help(title)
    }
}
