import CoreGraphics
import XCTest
@testable import ImageEngine

final class ImageProcessorTests: XCTestCase {
    func testCropCountsFromTopLeft() throws {
        let image = TestImages.quadrants(width: 100, height: 60)
        let topRight = try ImageProcessor.crop(image, to: CGRect(x: 50, y: 0, width: 50, height: 30))
        XCTAssertEqual(PixelSize(topRight), PixelSize(width: 50, height: 30))
        for (x, y) in [(0, 0), (49, 0), (0, 29), (49, 29)] {
            XCTAssertEqual(Pixel(topRight, x: x, y: y), .green)
        }
        let bottomLeft = try ImageProcessor.crop(image, to: CGRect(x: 0, y: 30, width: 50, height: 30))
        XCTAssertEqual(Pixel(bottomLeft, x: 10, y: 10), .blue)
    }

    func testRotate() throws {
        let image = TestImages.quadrants(width: 100, height: 60)
        let right = try ImageProcessor.rotate(image, .right)
        XCTAssertEqual(PixelSize(right), PixelSize(width: 60, height: 100))
        // Im Uhrzeigersinn: unten links wandert nach oben links.
        XCTAssertTrue(Pixel(right, x: 5, y: 5).isClose(to: .blue))
        XCTAssertTrue(Pixel(right, x: 55, y: 5).isClose(to: .red))
        let left = try ImageProcessor.rotate(image, .left)
        XCTAssertTrue(Pixel(left, x: 5, y: 5).isClose(to: .green))
        XCTAssertTrue(Pixel(left, x: 5, y: 95).isClose(to: .red))
    }

    func testResizeHasExactSizeAndKeepsPositions() throws {
        let image = TestImages.quadrants(width: 1919, height: 1079)
        for target in [PixelSize(width: 400, height: 225), PixelSize(width: 333, height: 777),
                       PixelSize(width: 2400, height: 1350)] {
            let result = try ImageProcessor.resize(image, to: target)
            XCTAssertEqual(PixelSize(result), target)
            let right = target.width * 3 / 4, bottom = target.height * 3 / 4
            XCTAssertTrue(Pixel(result, x: 20, y: 20).isClose(to: .red))
            XCTAssertTrue(Pixel(result, x: right, y: 20).isClose(to: .green))
            XCTAssertTrue(Pixel(result, x: 20, y: bottom).isClose(to: .blue))
            XCTAssertTrue(Pixel(result, x: right, y: bottom).isClose(to: .white))
        }
    }

    func testResizeKeepsEdgesOpaque() throws {
        // Mit Alphakanal, sonst bliebe eine durchscheinende Kante unbemerkt.
        let context = CGContext(data: nil, width: 1000, height: 700, bitsPerComponent: 8, bytesPerRow: 0,
                                space: ImageProcessor.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(TestImages.red)
        context.fill(CGRect(x: 0, y: 0, width: 1000, height: 700))
        let result = try ImageProcessor.resize(context.makeImage()!, to: PixelSize(width: 301, height: 211))
        for (x, y) in [(0, 0), (300, 0), (0, 210), (300, 210), (150, 0), (0, 100)] {
            XCTAssertTrue(Pixel(result, x: x, y: y).isClose(to: .red, tolerance: 2), "\(x),\(y)")
        }
    }

    func testResizeKeepsTransparencyOnlyWhereItExisted() throws {
        let target = PixelSize(width: 20, height: 20)
        let transparent = try ImageProcessor.resize(TestImages.transparent(width: 100, height: 100), to: target)
        XCTAssertTrue(ImageProcessor.hasAlpha(transparent))
        XCTAssertEqual(Pixel(transparent, x: 10, y: 10).a, 0)
        let opaque = try ImageProcessor.resize(TestImages.quadrants(width: 100, height: 100), to: target)
        XCTAssertFalse(ImageProcessor.hasAlpha(opaque))
    }

    func testResizeGrayImage() throws {
        let image = TestImages.gray(width: 100, height: 100)
        let result = try ImageProcessor.resize(image, to: PixelSize(width: 50, height: 50))
        XCTAssertTrue(Pixel(result, x: 25, y: 25).isClose(to: Pixel(image, x: 50, y: 50), tolerance: 3))
    }

    func testResizeKeepsProfileAndConversionChangesIt() throws {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let image = TestImages.quadrants(width: 100, height: 100, space: p3)
        let resized = try ImageProcessor.resize(image, to: PixelSize(width: 50, height: 50))
        XCTAssertEqual(resized.colorSpace?.name, CGColorSpace.displayP3)
        let converted = try ImageProcessor.convertedToSRGB(resized)
        XCTAssertEqual(converted.colorSpace?.name, CGColorSpace.sRGB)
        XCTAssertTrue(Pixel(converted, x: 5, y: 5).isClose(to: .red))
    }
}
