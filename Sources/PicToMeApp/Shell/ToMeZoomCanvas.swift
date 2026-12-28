import AppKit
import SwiftUI

/// Arbeitsfläche mit Zoom und Rollbalken. Der Inhalt ist immer nur so groß wie das Fenster und bekommt gesagt, wo das
/// Bild darin liegt. So bleiben Griffe und Linien bei jeder Stufe gleich groß, und auch 800 % brauchen kaum Speicher.
struct ToMeZoomCanvas<Content: View>: NSViewRepresentable {
    let zoom: ToMeZoom
    /// Größe des Bildes in Pixeln.
    let pixels: CGSize
    /// Freier Rand um das Bild.
    let margin: CGFloat
    @ViewBuilder let content: (CGRect) -> Content

    func makeNSView(context: Context) -> ToMeZoomScrollView { ToMeZoomScrollView(zoom: zoom) }

    func updateNSView(_ view: ToMeZoomScrollView, context: Context) {
        view.update(pixels: pixels, margin: margin, level: zoom.level) { AnyView(content($0)) }
    }
}

final class ToMeZoomScrollView: NSScrollView {
    private final class Document: NSView {
        override var isFlipped: Bool { true }
        override class var isCompatibleWithResponsiveScrolling: Bool { false }
    }

    private let zoom: ToMeZoom
    private let document = Document()
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private var pixels = CGSize(width: 1, height: 1)
    private var margin: CGFloat = 0
    private var level: Double?
    private var content: (CGRect) -> AnyView = { _ in AnyView(EmptyView()) }
    /// Lage des Bildes im Dokument.
    private(set) var imageRect = CGRect.zero

    // Sonst zeigt macOS beim Rollen kurz Flächen, für die der Inhalt noch nicht nachgerückt ist.
    override class var isCompatibleWithResponsiveScrolling: Bool { false }

    init(zoom: ToMeZoom) {
        self.zoom = zoom
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        automaticallyAdjustsContentInsets = false
        // Die Größe kommt vom Fenster, nicht vom Inhalt.
        host.sizingOptions = []
        document.addSubview(host)
        documentView = document
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    func update(pixels: CGSize, margin: CGFloat, level: Double?, content: @escaping (CGRect) -> AnyView) {
        self.content = content
        (self.pixels, self.margin, self.level) = (pixels, margin, level)
        arrange()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        arrange()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        arrange()
    }

    override func magnify(with event: NSEvent) {
        let next = zoom.current * (1 + event.magnification)
        let pointer = contentView.convert(event.locationInWindow, from: nil)
        zoom.use(next)
        level = zoom.level
        arrange(around: pointer)
    }

    /// Setzt Größe und Ausschnitt neu. Der Bildpunkt unter `anchor`, sonst in der Mitte, bleibt an seiner Stelle.
    private func arrange(around anchor: CGPoint? = nil) {
        let view = bounds.size
        guard view.width > 0, view.height > 0, pixels.width > 0, pixels.height > 0 else { return }
        let density = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let fit = max(0.0001, min((view.width - 2 * margin) / pixels.width * density,
                                  (view.height - 2 * margin) / pixels.height * density, 1))
        report(fit)

        let visible = contentView.bounds
        let point = anchor ?? CGPoint(x: visible.midX, y: visible.midY)
        let before = imageRect
        let scale = max(level ?? 0, fit) / density
        let size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        let area = CGSize(width: max(view.width, size.width + 2 * margin), height: max(view.height, size.height + 2 * margin))
        imageRect = CGRect(x: (area.width - size.width) / 2, y: (area.height - size.height) / 2,
                           width: size.width, height: size.height)
        if document.frame.size != area { document.setFrameSize(area) }
        if before.width > 0, before.size != size {
            let target = CGPoint(x: imageRect.minX + (point.x - before.minX) / before.width * size.width,
                                 y: imageRect.minY + (point.y - before.minY) / before.height * size.height)
            let origin = CGPoint(x: target.x - (point.x - visible.minX), y: target.y - (point.y - visible.minY))
            contentView.setBoundsOrigin(contentView.constrainBoundsRect(CGRect(origin: origin, size: view)).origin)
            reflectScrolledClipView(contentView)
        }
        draw()
    }

    @objc private func scrolled() { draw() }

    /// Rückt den Inhalt in den sichtbaren Ausschnitt.
    private func draw() {
        let visible = contentView.bounds
        host.frame = visible
        host.rootView = content(imageRect.offsetBy(dx: -visible.minX, dy: -visible.minY))
    }

    private func report(_ fit: Double) {
        guard zoom.fitLevel != fit else { return }
        // Nicht während SwiftUI gerade die Ansicht aktualisiert.
        Task { @MainActor [zoom] in if zoom.fitLevel != fit { zoom.fitLevel = fit } }
    }
}
