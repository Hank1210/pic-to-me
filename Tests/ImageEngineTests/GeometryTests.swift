import CoreGraphics
import XCTest
@testable import ImageEngine

final class GeometryTests: XCTestCase {
    // MARK: Seitenverhältnisse

    func testRatiosInBothOrientations() {
        XCTAssertNil(AspectRatio.free.value(in: .landscape))
        XCTAssertEqual(AspectRatio.square.value(in: .portrait), 1)
        XCTAssertEqual(AspectRatio.fourFive.value(in: .fourFiveNatural)!, 0.8, accuracy: 1e-9)
        XCTAssertEqual(AspectRatio.fourFive.value(in: .landscape)!, 1.25, accuracy: 1e-9)
        XCTAssertEqual(AspectRatio.sixteenNine.value(in: .landscape)!, 16.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(AspectRatio.sixteenNine.value(in: .portrait)!, 9.0 / 16, accuracy: 1e-9)
        XCTAssertEqual(AspectRatio.social.value(in: .landscape)!, 1.91, accuracy: 1e-9)
    }

    // MARK: Zuschnitt

    func testLargestCenteredRect() {
        let size = PixelSize(width: 4000, height: 3000)
        XCTAssertEqual(CropGeometry.largestCenteredRect(in: size, ratio: nil), size.bounds)
        XCTAssertEqual(CropGeometry.largestCenteredRect(in: size, ratio: 1),
                       CGRect(x: 500, y: 0, width: 3000, height: 3000))
        XCTAssertEqual(CropGeometry.largestCenteredRect(in: size, ratio: 16.0 / 9),
                       CGRect(x: 0, y: 375, width: 4000, height: 2250))
    }

    func testLargestRectStaysInsideForAllRatiosAndOddSizes() {
        for size in [PixelSize(width: 1, height: 1), PixelSize(width: 3, height: 1001),
                     PixelSize(width: 1919, height: 1079)] {
            for ratio in AspectRatio.allCases {
                for orientation in [Orientation.landscape, .portrait] {
                    let rect = CropGeometry.largestCenteredRect(in: size, ratio: ratio.value(in: orientation))
                    XCTAssertTrue(size.bounds.contains(rect), "\(ratio) \(size) \(rect)")
                    XCTAssertEqual(rect, rect.integral)
                    XCTAssertGreaterThanOrEqual(min(rect.width, rect.height), 1)
                }
            }
        }
    }

    func testPixelAlignedCutsOffWhatIsOutside() {
        let size = PixelSize(width: 100, height: 50)
        XCTAssertEqual(CropGeometry.pixelAligned(CGRect(x: -10, y: -10, width: 50, height: 30), in: size),
                       CGRect(x: 0, y: 0, width: 40, height: 20))
        XCTAssertEqual(CropGeometry.pixelAligned(CGRect(x: 90, y: 40, width: 50, height: 50), in: size),
                       CGRect(x: 90, y: 40, width: 10, height: 10))
        XCTAssertEqual(CropGeometry.pixelAligned(CGRect(x: 500, y: 500, width: 5, height: 5), in: size),
                       CGRect(x: 99, y: 49, width: 1, height: 1))
        XCTAssertEqual(CropGeometry.pixelAligned(CGRect(x: CGFloat.nan, y: 0, width: 5, height: 5), in: size),
                       size.bounds)
    }

    func testPixelAlignedKeepsSizeWhileMoving() {
        let size = PixelSize(width: 100, height: 100)
        for step in 0..<20 {
            let rect = CGRect(x: 10 + Double(step) / 20, y: 10, width: 30.4, height: 20)
            XCTAssertEqual(CropGeometry.pixelAligned(rect, in: size).width, 30)
        }
    }

    func testMovedStopsAtTheEdges() {
        let size = PixelSize(width: 100, height: 50)
        let rect = CGRect(x: 10, y: 10, width: 40, height: 20)
        XCTAssertEqual(CropGeometry.moved(rect, by: CGSize(width: 5, height: -3), in: size).origin, CGPoint(x: 15, y: 7))
        XCTAssertEqual(CropGeometry.moved(rect, by: CGSize(width: 999, height: 999), in: size),
                       CGRect(x: 60, y: 30, width: 40, height: 20))
        XCTAssertEqual(CropGeometry.moved(rect, by: CGSize(width: -999, height: -999), in: size).origin, .zero)
    }

    // MARK: Skalieren

    func testResizeByLongerSide() {
        XCTAssertEqual(ResizeCalculator.size(of: PixelSize(width: 4000, height: 3000), longerSide: 1200),
                       PixelSize(width: 1200, height: 900))
        XCTAssertEqual(ResizeCalculator.size(of: PixelSize(width: 3000, height: 4000), longerSide: 1200),
                       PixelSize(width: 900, height: 1200))
    }

    func testResizeByWidthHeightAndPercent() {
        let source = PixelSize(width: 1920, height: 1080)
        XCTAssertEqual(ResizeCalculator.size(of: source, width: 1000), PixelSize(width: 1000, height: 563))
        XCTAssertEqual(ResizeCalculator.size(of: source, height: 540), PixelSize(width: 960, height: 540))
        XCTAssertEqual(ResizeCalculator.size(of: source, percent: 50), PixelSize(width: 960, height: 540))
    }

    func testResizeSurvivesExtremeInput() {
        XCTAssertEqual(ResizeCalculator.size(of: PixelSize(width: 10_000, height: 1), longerSide: 100),
                       PixelSize(width: 100, height: 1))
        XCTAssertEqual(ResizeCalculator.size(of: PixelSize(width: 100, height: 100), percent: 0),
                       PixelSize(width: 1, height: 1))
        XCTAssertEqual(ResizeCalculator.size(of: PixelSize(width: 100, height: 100), percent: .nan),
                       PixelSize(width: 1, height: 1))
        _ = ResizeCalculator.size(of: PixelSize(width: 1, height: 10_000), width: .max)
    }

    func testResizeSpec() {
        let source = PixelSize(width: 4000, height: 3000)
        let exact = PixelSize(width: 10, height: 99)
        let expected: [(ResizeSpec, PixelSize, ResizeSpec)] = [
            (.original, source, .original),
            (.longerSide(1200), PixelSize(width: 1200, height: 900), .longerSide(1200)),
            (.width(800), PixelSize(width: 800, height: 600), .height(800)),
            (.height(300), PixelSize(width: 400, height: 300), .width(300)),
            (.percent(10), PixelSize(width: 400, height: 300), .percent(10)),
            (.exact(exact), exact, .exact(PixelSize(width: 99, height: 10))),
        ]
        for (spec, size, rotated) in expected {
            XCTAssertEqual(spec.size(for: source), size)
            XCTAssertEqual(spec.rotated, rotated)
        }
    }

    func testUpscalingIsDetected() {
        let source = PixelSize(width: 1000, height: 500)
        XCTAssertFalse(ResizeCalculator.isUpscaling(from: source, to: source))
        XCTAssertFalse(ResizeCalculator.isUpscaling(from: source, to: PixelSize(width: 800, height: 400)))
        XCTAssertTrue(ResizeCalculator.isUpscaling(from: source, to: PixelSize(width: 800, height: 501)))
    }
}

private extension Orientation {
    static var fourFiveNatural: Orientation { AspectRatio.fourFive.naturalOrientation }
}
