import CoreGraphics
import XCTest
@testable import ImageEngine

final class CropHandleTests: XCTestCase {
    private let size = PixelSize(width: 1000, height: 600)
    private let start = CGRect(x: 200, y: 100, width: 400, height: 300)

    private func drag(_ handle: CropHandle, _ x: CGFloat, _ y: CGFloat, ratio: CGFloat? = nil) -> CGRect {
        CropGeometry.dragged(start, handle: handle, by: CGSize(width: x, height: y), in: size, ratio: ratio)
    }

    func testHitTesting() {
        func at(_ x: CGFloat, _ y: CGFloat) -> CropHandle? {
            CropHandle.at(CGPoint(x: x, y: y), in: start, tolerance: 12)
        }
        XCTAssertEqual(at(195, 95), .topLeft)
        XCTAssertEqual(at(400, 105), .top)
        XCTAssertEqual(at(605, 250), .right)
        XCTAssertEqual(at(598, 405), .bottomRight)
        XCTAssertEqual(at(400, 250), .inside)
        XCTAssertNil(at(150, 250))
        // Auch ein winziger Rahmen lässt sich noch verschieben.
        XCTAssertEqual(CropHandle.at(CGPoint(x: 5, y: 5), in: CGRect(x: 0, y: 0, width: 10, height: 10), tolerance: 12),
                       .inside)
    }

    func testFreeDragMovesOnlyTheGrabbedEdges() {
        XCTAssertEqual(drag(.right, 50, 999), CGRect(x: 200, y: 100, width: 450, height: 300))
        XCTAssertEqual(drag(.topLeft, 10, 20), CGRect(x: 210, y: 120, width: 390, height: 280))
        XCTAssertEqual(drag(.bottom, 999, -50), CGRect(x: 200, y: 100, width: 400, height: 250))
        XCTAssertEqual(drag(.inside, 30.4, -20.4), CGRect(x: 230, y: 80, width: 400, height: 300))
    }

    func testDragStopsAtImageEdgeAndMinimum() {
        XCTAssertEqual(drag(.bottomRight, 9999, 9999), CGRect(x: 200, y: 100, width: 800, height: 500))
        XCTAssertEqual(drag(.topLeft, 9999, 9999), CGRect(x: 584, y: 384, width: 16, height: 16))
    }

    func testRatioIsKeptAtCorner() {
        XCTAssertEqual(drag(.bottomRight, 200, 0, ratio: 2), CGRect(x: 200, y: 100, width: 600, height: 300))
        // Der Bildrand begrenzt beide Seiten: unten sind 500 Pixel frei, rechts 800.
        XCTAssertEqual(drag(.bottomRight, 9999, 9999, ratio: 1), CGRect(x: 200, y: 100, width: 500, height: 500))
    }

    func testRatioAtEdgeGrowsFromTheMiddle() {
        XCTAssertEqual(drag(.right, 50, 0, ratio: 1), CGRect(x: 200, y: 25, width: 450, height: 450))
        // Oben ist kein Platz mehr: Der Rahmen rutscht nach unten, statt zu stoppen.
        XCTAssertEqual(drag(.right, 180, 0, ratio: 1), CGRect(x: 200, y: 0, width: 580, height: 580))
    }

    func testEveryDragStaysInsideAndKeepsTheFixedEdge() {
        for size in [size, PixelSize(width: 9, height: 2000), PixelSize(width: 1, height: 1)] {
            let start = size.bounds
            for handle in CropHandle.allCases {
                for ratio in [nil, 1, 16.0 / 9, 1 / 1.91] as [CGFloat?] {
                    for x in stride(from: -1500.3, through: 1500, by: 271.7) {
                        for y in stride(from: -1500.3, through: 1500, by: 271.7) {
                            let rect = CropGeometry.dragged(start, handle: handle, by: CGSize(width: x, height: y),
                                                            in: size, ratio: ratio)
                            XCTAssertTrue(size.bounds.contains(rect), "\(handle) \(rect)")
                            XCTAssertEqual(rect, rect.integral)
                            XCTAssertGreaterThanOrEqual(min(rect.width, rect.height), 1)
                            if handle.horizontal < 0 { XCTAssertEqual(rect.maxX, start.maxX) }
                            if handle.vertical > 0 { XCTAssertEqual(rect.minY, start.minY) }
                        }
                    }
                }
            }
        }
    }

    func testRotatedRect() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 50)
        let right = CropGeometry.rotated(rect, in: size, .right)
        XCTAssertEqual(right, CGRect(x: 530, y: 10, width: 50, height: 100))
        XCTAssertEqual(CropGeometry.rotated(right, in: PixelSize(width: 600, height: 1000), .left), rect)
    }
}

final class ImageEditTests: XCTestCase {
    private let source = PixelSize(width: 100, height: 60)

    func testNothingDoneReturnsTheOriginal() throws {
        let edit = ImageEdit()
        XCTAssertFalse(edit.isCropped)
        XCTAssertEqual(PixelSize(try edit.apply(to: TestImages.quadrants(width: 100, height: 60))), source)
    }

    func testFullFrameIsNoCrop() {
        var edit = ImageEdit()
        edit.crop(to: source.bounds, source: source)
        XCTAssertFalse(edit.isCropped)
    }

    func testRepeatedCropAndRotationMatchTheSinglePixelSteps() throws {
        // Dieselben Schritte einmal über die Beschreibung, einmal direkt auf Pixeln.
        let image = TestImages.quadrants(width: 100, height: 60)
        var edit = ImageEdit()
        var direct = image
        func crop(_ rect: CGRect) throws {
            edit.crop(to: rect, source: source)
            direct = try ImageProcessor.crop(direct, to: rect)
        }
        func rotate(_ rotation: Rotation) throws {
            edit.rotate(rotation, source: source)
            direct = try ImageProcessor.rotate(direct, rotation)
        }
        try crop(CGRect(x: 30, y: 10, width: 60, height: 45))
        try rotate(.right)
        try crop(CGRect(x: 5, y: 10, width: 35, height: 40))
        try rotate(.right)
        try rotate(.right)
        try crop(CGRect(x: 2, y: 3, width: 30, height: 35))
        try rotate(.left)

        let result = try edit.apply(to: image)
        XCTAssertEqual(PixelSize(result), PixelSize(direct))
        XCTAssertEqual(edit.size(from: source), PixelSize(direct))
        var colors = Set<Int>()
        for x in stride(from: 0, to: result.width, by: 3) {
            for y in stride(from: 0, to: result.height, by: 3) {
                let pixel = Pixel(result, x: x, y: y)
                XCTAssertTrue(pixel.isClose(to: Pixel(direct, x: x, y: y)), "\(x),\(y)")
                colors.insert(pixel.r / 128 * 4 + pixel.g / 128 * 2 + pixel.b / 128)
            }
        }
        XCTAssertGreaterThan(colors.count, 1, "Der Ausschnitt muss mehrere Farben zeigen, sonst prüft er nichts")
    }

    func testFourTurnsAreIdentity() {
        var edit = ImageEdit()
        edit.crop(to: CGRect(x: 1, y: 2, width: 30, height: 40), source: source)
        let before = edit
        for _ in 0..<4 { edit.rotate(.left, source: source) }
        XCTAssertEqual(edit, before)
    }
}
