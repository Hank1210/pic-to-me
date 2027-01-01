import ImageEngine
import RenameEngine
import SwiftUI
import ToMeKit

/// Wählt zwischen bisheriger Oberfläche und neuem Design.
struct MainView: View {
    let model: ImageModel
    let shell: ToMeShellState

    var body: some View {
        if shell.usesNewDesign { DesignView(model: model, shell: shell) } else { ContentView(model: model) }
    }
}

/// Neues Design: füllt das gemeinsame Fenster-Gerüst mit den Inhalten von Pic to me.
struct DesignView: View {
    @Bindable var model: ImageModel
    let shell: ToMeShellState
    @State private var isDropTarget = false

    var body: some View {
        // Einmal je Durchlauf rechnen; Liste, Inspektor, Hauptaktion und Statusleiste zeigen denselben Stand.
        let plan = model.batch.flatMap { $0.mode == .resize ? nil : $0.plan }
        ToMeWindow(state: shell, title: model.title, subtitle: model.sizeText, badge: badge) {
            ToMeRecentList(recents: shell.recents, title: loc("Zuletzt verwendet", "Recent"),
                           emptyText: loc("Noch keine Bilder", "No images yet"),
                           clearTitle: loc("Liste leeren", "Clear List"), symbol: "photo") { url in
                // Ein Klick auf das geöffnete Bild würde es neu laden und die Bearbeitung verwerfen.
                if url.standardizedFileURL != openedFile?.standardizedFileURL { Task { await model.open([url]) } }
            }
        } canvas: {
            ZStack { canvas(plan) }
                .animation(ToMeTokens.fade, value: contentKind)
                .overlay {
                    if isDropTarget { Rectangle().strokeBorder(Color.accentColor, lineWidth: 4).transition(.opacity) }
                }
                .animation(ToMeTokens.fade, value: isDropTarget)
        } inspector: {
            DesignInspector(model: model, plan: plan)
        } status: {
            DesignStatus(model: model, plan: plan)
        } statusTools: {
            if model.image != nil, model.batch == nil {
                ToMeZoomControl(zoom: shell.zoom, texts: .init(
                    zoom: loc("Zoom", "Zoom"), zoomIn: loc("Vergrößern (⌘+)", "Zoom in (⌘+)"),
                    zoomOut: loc("Verkleinern (⌘−)", "Zoom out (⌘−)"), fit: loc("Einpassen", "Fit in Window")))
            }
        }
        .onDrop(of: ImageDrop.types, delegate: ImageDrop(model: model, isTargeted: $isDropTarget))
        .toolbar(id: shell.toolbarID) { toolbar(plan) }
        .onAppear { shell.recents.reload() }
        .onChange(of: openedFile, initial: true) { if let openedFile { shell.recents.note(openedFile) } }
        // Ein anderes Bild oder ein übernommener Zuschnitt ist zuerst wieder ganz zu sehen.
        .onChange(of: model.imageID) { shell.zoom.fit() }
        .onChange(of: model.size) { shell.zoom.fit() }
        .task(id: model.exportKey) { await model.updateEstimate() }
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil },
                                                        set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        }
        // Beim Wechsel der Sprache alles neu aufbauen.
        .id(model.language)
    }

    /// Die eine geöffnete Datei. Längere Listen kommen nicht zu „Zuletzt verwendet“, sie würden alles andere verdrängen.
    private var openedFile: URL? {
        guard let batch = model.batch else { return model.sourceURL }
        return batch.items.count == 1 ? batch.items.first?.url : nil
    }

    // MARK: Arbeitsfläche

    private enum ContentKind { case empty, image, list }
    private var contentKind: ContentKind { model.batch != nil ? .list : model.image != nil ? .image : .empty }

    @ViewBuilder private func canvas(_ plan: RenamePlan?) -> some View {
        if let batch = model.batch {
            DesignBatchList(batch: batch, plan: plan).transition(.opacity)
        } else if let image = model.image {
            let pixels = CGSize(width: image.width, height: image.height)
            ToMeZoomCanvas(zoom: shell.zoom, pixels: pixels, margin: CropCanvas.margin) { rect in
                CropScene(model: model, image: image, imageRect: rect, hasShadow: true,
                          showsPixels: rect.width > pixels.width)
            }
                .safeAreaInset(edge: .bottom, spacing: 0) { if !model.isResizingOnly { cropBar } }
                .background(Color(nsColor: .underPageBackgroundColor))
                .transition(.opacity)
        } else {
            ToMeEmptyState(icon: NSApp.applicationIconImage, name: AppIdentity.name, claim: AppIdentity.claim,
                           text: model.task.dropText,
                           buttonTitle: model.task == .crop ? loc("Bild wählen …", "Choose Image…")
                                                            : loc("Bilder wählen …", "Choose Images…")) {
                model.showOpenPanel()
            }
            .transition(.opacity)
        }
    }

    private var cropBar: some View {
        ToMeFloatingBar {
            Picker(loc("Seitenverhältnis", "Aspect ratio"),
                   selection: Binding(get: { model.ratio }, set: { model.select($0) })) {
                ForEach(AspectRatio.allCases, id: \.self) { ratio in
                    Text(verbatim: ratio == .free ? loc("Frei", "Free") : ratio.rawValue).tag(ratio)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            icon(loc("Zwischen Hoch- und Querformat wechseln", "Switch between portrait and landscape"),
                 model.orientation == .portrait ? "rectangle.portrait" : "rectangle") { model.toggleOrientation() }
                .disabled(!model.canToggleOrientation)
            icon(model.resetRestoresImage
                 ? loc("Zuschnitt aufheben und das ganze Bild zeigen (Esc)", "Remove the crop and show the whole image (Esc)")
                 : loc("Rahmen zurücksetzen (Esc)", "Reset the frame (Esc)"), "arrow.counterclockwise") { model.resetCrop() }
                .keyboardShortcut(model.isEditingField ? nil : .cancelAction)
                .disabled(!model.canResetCrop)
            Button(loc("Zuschneiden", "Crop")) { model.applyCrop() }
                // Ohne `.defaultAction`, damit nur die Hauptaktion in der Toolbar farbig ist.
                .keyboardShortcut(model.isEditingField ? nil : KeyboardShortcut(.return, modifiers: []))
                .help(loc("Zuschnitt übernehmen (Enter)", "Apply the crop (Enter)"))
                .disabled(!model.canCrop)
        }
        .labelStyle(.iconOnly)
    }

    /// In der Toolbar ist `title` auch die Beschriftung unter dem Symbol und im Anpassen-Fenster.
    private func icon(_ title: String, _ symbol: String, help: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol) }.help(help ?? title)
    }

    // MARK: Toolbar

    /// Anpassbar über „Symbolleiste anpassen …“. Fest sind Aufgabenwahl und Hauptaktion: An ihr hängt ⌘↩.
    @ToolbarContentBuilder private func toolbar(_ plan: RenamePlan?) -> some CustomizableToolbarContent {
        // Beim Stapel gibt es nichts zu drehen; die Knöpfe bleiben gesperrt stehen, damit die Anordnung gleich bleibt.
        let canRotate = model.image != nil && model.batch == nil
        ToolbarItem(id: "startOver", placement: .navigation) {
            icon(loc("Neu beginnen", "Start Over"), "xmark.circle",
                 help: loc("Bild oder Liste schließen und neu beginnen (⌘N); die Dateien bleiben unverändert",
                           "Close the image or list and start over (⌘N); the files stay unchanged")) { model.startOver() }
                .disabled(!model.canStartOver)
        }
        ToolbarItem(id: "tasks", placement: .principal) { tasks }
            .customizationBehavior(.disabled)
        ToolbarItem(id: "rotateLeft", placement: .primaryAction) {
            icon(loc("Nach links drehen", "Rotate Left"), "rotate.left",
                 help: loc("Nach links drehen (⌘L)", "Rotate left (⌘L)")) { model.rotate(.left) }
                .disabled(!canRotate)
        }
        ToolbarItem(id: "rotateRight", placement: .primaryAction) {
            icon(loc("Nach rechts drehen", "Rotate Right"), "rotate.right",
                 help: loc("Nach rechts drehen (⌘R)", "Rotate right (⌘R)")) { model.rotate(.right) }
                .disabled(!canRotate)
        }
        ToolbarItem(id: "settings", placement: .primaryAction) {
            SettingsLink { Label(loc("Einstellungen", "Settings"), systemImage: "gearshape") }
                .help(loc("Sprache, Format, Dateinamen und Speicherort (⌘,)",
                          "Language, format, file names and save location (⌘,)"))
        }
        ToolbarItem(id: "inspector", placement: .primaryAction) {
            icon(loc("Inspektor", "Inspector"), "sidebar.trailing",
                 help: loc("Inspektor ein- oder ausblenden (⌥⌘I)", "Show or hide the inspector (⌥⌘I)")) {
                shell.showsInspector.toggle()
            }
        }
        ToolbarItem(id: "main", placement: .primaryAction) { mainAction(plan) }
            .customizationBehavior(.disabled)
    }

    private var tasks: some View {
        let all = ImageTask.allCases
        return ToMeSegmentedControl(
            label: loc("Aufgabe", "Task"),
            segments: all.map { task in
                .init(title: task.shortTitle, help: model.reasonAgainst(task) ?? "\(task.title): \(task.help)",
                      isEnabled: model.canUse(task))
            },
            selection: all.firstIndex(of: model.task)
        ) { index in Task { await model.use(all[index]) } }
    }

    /// Der einzige farbige Knopf im Fenster.
    @ViewBuilder private func mainAction(_ plan: RenamePlan?) -> some View {
        if let batch = model.batch {
            let count = batch.pendingCount(plan)
            Button(batch.startTitle(count)) {
                // Beendet die Eingabe, damit ⌘Z danach der Umbenennung gilt und nicht dem Text.
                NSApp.keyWindow?.makeFirstResponder(nil)
                batch.start()
            }
            .buttonStyle(.borderedProminent)
            // Beim reinen Skalieren gilt ⌘S aus dem Menü.
            .keyboardShortcut(plan == nil ? nil : KeyboardShortcut(.return, modifiers: .command))
            .help(batch.startHelp)
            .disabled(count == 0 || batch.isRunning
                      || plan.map { batch.isInspecting || !$0.isExecutable } ?? false)
        } else {
            Button(loc("Speichern", "Save")) { Task { await model.saveCopy() } }
                .buttonStyle(.borderedProminent)
                .help(loc("Als Kopie speichern (⌘S); das Original bleibt unverändert",
                          "Save as a copy (⌘S); the original stays unchanged"))
                .disabled(model.image == nil || model.isSaving)
        }
    }

    private var badge: ToMeBadge {
        ToMeBadge(title: loc("Lokal", "Local"), symbol: "lock",
                  help: loc("Alles bleibt auf diesem Mac; die App hat keinen Netzwerkzugriff.",
                            "Everything stays on this Mac; the app has no network access."))
    }
}

/// Liste der Bilder; beim Umbenennen mit altem und neuem Namen.
struct DesignBatchList: View {
    let batch: BatchModel
    let plan: RenamePlan?
    @State private var selection = Set<BatchItem.ID>()

    var body: some View {
        List(selection: $selection) {
            ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                BatchRow(item: item, output: item.preview.map { batch.outputSize(for: $0.size) },
                         entry: plan?.entries[index])
            }
            .onMove(perform: plan == nil || batch.isRunning ? nil : { batch.move(from: $0, to: $1) })
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: BatchItem.ID.self) { ids in
            Button(loc("Aus der Liste entfernen", "Remove from List")) { batch.remove(ids) }
                .disabled(ids.isEmpty || batch.isRunning)
        }
        .onDeleteCommand { batch.remove(selection) }
        .modifier(BatchUpdates(batch: batch))
    }
}

/// Seitenleiste, Inspektor und Zoom im Menü „Darstellung“. Ohne neues Design leer.
struct ShellCommands: View {
    let model: ImageModel
    let shell: ToMeShellState

    var body: some View {
        if shell.usesNewDesign {
            Button(shell.showsSidebar ? loc("Seitenleiste ausblenden", "Hide Sidebar")
                                      : loc("Seitenleiste einblenden", "Show Sidebar")) { shell.showsSidebar.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button(shell.showsInspector ? loc("Inspektor ausblenden", "Hide Inspector")
                                        : loc("Inspektor einblenden", "Show Inspector")) { shell.showsInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
            Group {
                Button(loc("Vergrößern", "Zoom In")) { shell.zoom.zoomIn() }
                    .keyboardShortcut("+")
                    .disabled(!shell.zoom.canZoomIn)
                Button(loc("Verkleinern", "Zoom Out")) { shell.zoom.zoomOut() }
                    .keyboardShortcut("-")
                    .disabled(shell.zoom.isFitting)
                // ⌘0 bis ⌘6 gehören den Bildgrößen.
                Button(loc("Einpassen", "Fit in Window")) { shell.zoom.fit() }
                    .keyboardShortcut("9")
                    .disabled(shell.zoom.isFitting)
            }
            .disabled(model.image == nil || model.batch != nil)
            Divider()
            Button(loc("Symbolleiste anpassen …", "Customize Toolbar…")) {
                NSApp.sendAction(#selector(NSWindow.runToolbarCustomizationPalette(_:)), to: nil, from: nil)
            }
        }
    }
}
