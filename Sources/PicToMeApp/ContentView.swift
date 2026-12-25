import ImageEngine
import SwiftUI

struct ContentView: View {
    @Bindable var model: ImageModel
    @State private var isDropTarget = false

    var body: some View {
        ZStack {
            if let batch = model.batch {
                BatchView(batch: batch, customPresets: model.customPresets) { model.closeBatch() }
            } else if let image = model.image {
                VStack(spacing: 0) {
                    CropBar(model: model)
                    Divider()
                    CropCanvas(model: model, image: image)
                    Divider()
                    ResizeBar(model: model)
                    ExportBar(model: model, settings: model.settings)
                }
            } else {
                EmptyState(isDropTarget: isDropTarget) { model.showOpenPanel() }
            }
            if model.isLoading || model.isSaving { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 820, minHeight: 520)
        .overlay {
            if isDropTarget, model.loaded != nil || model.batch != nil {
                Rectangle().strokeBorder(Color.accentColor, lineWidth: 4)
            }
        }
        .overlay(alignment: .bottom) {
            if let file = model.savedFile, model.batch == nil {
                SavedToast(file: file) { model.savedFile = nil }
                    .padding(.bottom, 100)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.savedFile)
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
                Text(loc("Mehrere Bilder oder ein Ordner werden zusammen skaliert oder umbenannt. Klicken zum Auswählen.",
                         "Multiple images or a folder are resized or renamed together. Click to choose."))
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
