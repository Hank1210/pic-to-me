import AppKit
import ImageEngine
import SwiftUI

/// Zeigt das Bild vollständig an, höchstens in Originalgröße, mit dem Zuschnitt-Rahmen darüber.
struct CropCanvas: View {
    let model: ImageModel
    let image: CGImage
    @Environment(\.displayScale) private var displayScale

    /// Rand um das Bild; darin liegen die äußere Hälfte der Griffe und die Größenanzeige.
    static let margin: CGFloat = 36

    var body: some View {
        GeometryReader { geometry in
            CropScene(model: model, image: image, imageRect: imageRect(in: geometry.size))
        }
    }

    private func imageRect(in view: CGSize) -> CGRect {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let scale = max(0.0001, min((view.width - 2 * Self.margin) / width, (view.height - 2 * Self.margin) / height,
                                    1 / displayScale))
        return CGRect(x: (view.width - width * scale) / 2, y: (view.height - height * scale) / 2,
                      width: width * scale, height: height * scale)
    }
}

/// Bild und Zuschnitt-Rahmen an einer vorgegebenen Stelle der Ansicht.
struct CropScene: View {
    let model: ImageModel
    let image: CGImage
    let imageRect: CGRect
    /// Leichter Schatten unter dem Bild, im neuen Design.
    var hasShadow = false
    /// Stark vergrößert sollen einzelne Pixel zu sehen sein.
    var showsPixels = false

    var body: some View {
        // Das Bild liegt als Überlagerung: Vergrößert ist es größer als die Ansicht und darf sie nicht mitwachsen lassen.
        Color.clear
            .overlay(alignment: .topLeading) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(showsPixels ? .none : .high)
                    .frame(width: imageRect.width, height: imageRect.height)
                    .shadow(color: .black.opacity(hasShadow ? 0.25 : 0), radius: 6, y: 2)
                    .offset(x: imageRect.minX, y: imageRect.minY)
            }
            .overlay {
                if !model.isResizingOnly {
                    CropOverlay(model: model, imageRect: imageRect, scale: imageRect.width / CGFloat(image.width))
                }
            }
            .contentShape(Rectangle())
            // Wie beim Zuschneiden: Ein Klick ins Bild beendet die Eingabe in einem Zahlenfeld.
            .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
    }
}

/// Rahmen, Abdunklung und Mausbedienung. Eigene Ansicht, damit beim Ziehen nicht auch das Bild neu gezeichnet wird.
private struct CropOverlay: View {
    let model: ImageModel
    let imageRect: CGRect
    /// Punkte je Bildpixel.
    let scale: CGFloat

    private struct Drag {
        let location: CGPoint
        let frame: CGRect
        let handle: CropHandle?
    }

    @State private var drag: Drag?
    @GestureState private var isDragging = false

    private static let tolerance: CGFloat = 12

    /// Der Rahmen in Koordinaten der Ansicht.
    private var frame: CGRect {
        let crop = model.cropFrame
        return CGRect(x: imageRect.minX + crop.minX * scale, y: imageRect.minY + crop.minY * scale,
                      width: crop.width * scale, height: crop.height * scale)
    }

    var body: some View {
        let frame = frame
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(imageRect)
                path.addRect(frame)
            }
            .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))

            if isDragging, drag?.handle != nil {
                thirds(frame).stroke(.white.opacity(0.7), lineWidth: 1).shadow(color: .black.opacity(0.5), radius: 1)
            }
            Path(frame).stroke(.white, lineWidth: 1).shadow(color: .black.opacity(0.6), radius: 1)
            grips(frame).stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.6), radius: 1)

            Text(verbatim: sizeText)
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.regularMaterial, in: Capsule())
                .fixedSize()
                .position(x: frame.midX, y: frame.maxY + 20)
        }
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .onContinuousHover { phase in
            guard !isDragging else { return }
            switch phase {
            case .active(let point): cursor(for: CropHandle.at(point, in: frame, tolerance: Self.tolerance)).set()
            case .ended: NSCursor.arrow.set()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(loc("Zuschnitt-Rahmen", "Crop frame"))
    }

    private var sizeText: String {
        let frame = "\(Int(model.cropFrame.width)) × \(Int(model.cropFrame.height))"
        guard model.isResized, let output = model.outputSize else { return "\(frame) px" }
        return "\(frame) → \(output.width) × \(output.height) px"
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                // Eine abgebrochene Bewegung meldet kein Ende; der neue Startpunkt verrät die nächste.
                if drag?.location != value.startLocation {
                    // Ein Klick ins Bild beendet die Eingabe in einem Zahlenfeld.
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    drag = Drag(location: value.startLocation, frame: model.cropFrame,
                                handle: CropHandle.at(value.startLocation, in: frame, tolerance: Self.tolerance))
                }
                guard let drag, let handle = drag.handle else { return }
                model.dragFrame(from: drag.frame, handle: handle,
                                by: CGSize(width: value.translation.width / scale,
                                           height: value.translation.height / scale),
                                locksRatio: NSEvent.modifierFlags.contains(.shift))
            }
            .onEnded { _ in drag = nil }
    }

    private func thirds(_ rect: CGRect) -> Path {
        Path { path in
            for part in [1.0 / 3, 2.0 / 3] {
                path.move(to: CGPoint(x: rect.minX + rect.width * part, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * part, y: rect.maxY))
                path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * part))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * part))
            }
        }
    }

    /// Winkel an den Ecken, kurze Striche in der Mitte der Kanten.
    private func grips(_ rect: CGRect) -> Path {
        let length = min(18, rect.width / 4, rect.height / 4)
        return Path { path in
            for (x, dx) in [(rect.minX, length), (rect.maxX, -length)] {
                for (y, dy) in [(rect.minY, length), (rect.maxY, -length)] {
                    path.move(to: CGPoint(x: x + dx, y: y))
                    path.addLine(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x, y: y + dy))
                }
                path.move(to: CGPoint(x: x, y: rect.midY - length / 2))
                path.addLine(to: CGPoint(x: x, y: rect.midY + length / 2))
            }
            for y in [rect.minY, rect.maxY] {
                path.move(to: CGPoint(x: rect.midX - length / 2, y: y))
                path.addLine(to: CGPoint(x: rect.midX + length / 2, y: y))
            }
        }
    }

    private func cursor(for handle: CropHandle?) -> NSCursor {
        guard let handle else { return .arrow }
        if handle == .inside { return .openHand }
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition = switch handle {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .left: .left
            case .right: .right
            case .bottomLeft: .bottomLeft
            case .bottom: .bottom
            case .bottomRight, .inside: .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        switch handle {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        default: return .crosshair
        }
    }
}
