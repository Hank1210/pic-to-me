import ImageEngine
import SwiftUI

struct ContentView: View {
    @Bindable var model: ImageModel
    @State private var isDropTarget = false

    var body: some View {
        VStack(spacing: 0) {
            TaskBar(model: model)
            Divider()
            content
        }
        // Beim Wechsel der Sprache alles neu aufbauen.
        .id(model.language)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 920, minHeight: 560)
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
        .onDrop(of: ImageDrop.types, delegate: ImageDrop(model: model, isTargeted: $isDropTarget))
        .navigationTitle(model.title)
        .navigationSubtitle(Text(verbatim: model.sizeText))
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil },
                                                        set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        }
    }

    private var content: some View {
        ZStack {
            if let batch = model.batch {
                // Wurde vor der Liste ein anderes Bild bearbeitet, führt ein Knopf dorthin zurück.
                BatchView(batch: batch, customPresets: model.customPresets,
                          backToImage: model.loaded != nil && batch.items.count != 1 ? { model.closeBatch() } : nil)
            } else if let image = model.image {
                VStack(spacing: 0) {
                    if !model.isResizingOnly {
                        CropBar(model: model)
                        Divider()
                    }
                    CropCanvas(model: model, image: image)
                    Divider()
                    ResizeBar(model: model)
                    ExportBar(model: model, settings: model.settings)
                }
            } else {
                EmptyState(task: model.task, isDropTarget: isDropTarget) { model.showOpenPanel() }
            }
            if model.isLoading || model.isSaving { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Großes Ablagefeld, solange kein Bild geöffnet ist.
struct EmptyState: View {
    let task: ImageTask
    let isDropTarget: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 12) {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                    Text(verbatim: AppIdentity.name)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(Color.primary)
                    Text(verbatim: AppIdentity.claim)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                .padding(.bottom, 20)
                Image(systemName: task == .crop ? "photo.badge.plus" : "photo.on.rectangle.angled")
                    .font(.system(size: 32, weight: .light))
                Text(task.dropText)
                    .font(.title2)
                Text(hint)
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

    private var hint: String {
        task == .crop
            ? loc("Mehrere Bilder oder ein Ordner werden zusammen skaliert oder umbenannt. Klicken zum Auswählen.",
                  "Multiple images or a folder are resized or renamed together. Click to choose.")
            : loc("Ein Bild, mehrere oder ein ganzer Ordner. Klicken zum Auswählen.",
                  "One image, several or a whole folder. Click to choose.")
    }
}

extension ImageTask {
    /// Aufforderung im leeren Fenster.
    var dropText: String {
        switch self {
        case .crop: loc("Bild hierher ziehen oder ⌘V", "Drop an image here or press ⌘V")
        case .resize: loc("Bilder zum Skalieren hierher ziehen", "Drop images here to resize them")
        case .rename: loc("Bilder zum Umbenennen hierher ziehen", "Drop images here to rename them")
        case .both: loc("Bilder zum Skalieren und Umbenennen hierher ziehen", "Drop images here to resize and rename them")
        }
    }
}
