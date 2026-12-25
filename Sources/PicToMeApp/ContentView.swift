import ImageEngine
import SwiftUI

struct ContentView: View {
    @Bindable var model: ImageModel
    @State private var isDropTarget = false

    var body: some View {
        ZStack {
            if let loaded = model.loaded {
                ImageCanvas(image: loaded.image)
            } else {
                EmptyState(isDropTarget: isDropTarget) { model.showOpenPanel() }
            }
            if model.isLoading { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 640, minHeight: 440)
        .overlay {
            if isDropTarget, model.loaded != nil {
                Rectangle().strokeBorder(Color.accentColor, lineWidth: 4)
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: ImageDrop.types, isTargeted: $isDropTarget) { ImageDrop.handle($0, model: model) }
        .navigationTitle(model.title)
        .navigationSubtitle(Text(verbatim: model.sizeText))
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil },
                                                        set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        }
    }
}

/// Zeigt das Bild vollständig an, höchstens in Originalgröße.
struct ImageCanvas: View {
    let image: CGImage
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Image(decorative: image, scale: displayScale)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: CGFloat(image.width) / displayScale, maxHeight: CGFloat(image.height) / displayScale)
            .padding(24)
    }
}

/// Großes Ablagefeld, solange kein Bild geöffnet ist.
struct EmptyState: View {
    let isDropTarget: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 12) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 48, weight: .light))
                Text(loc("Bild hierher ziehen oder ⌘V", "Drop an image here or press ⌘V"))
                    .font(.title2)
                Text(loc("Klicken, um eine Datei zu öffnen", "Click to open a file"))
                    .font(.callout)
            }
            .foregroundStyle(isDropTarget ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isDropTarget ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                                  style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(24)
    }
}
