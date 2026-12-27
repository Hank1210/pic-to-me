import CWebP
import XCTest

final class WebPLibraryTests: XCTestCase {
    /// Hält Quellcode, Update-Skript und THIRD_PARTY_NOTICES.md auf demselben Stand.
    func testBundledVersion() {
        XCTAssertEqual(WebPGetEncoderVersion(), 0x010600)
    }

    /// Scheitert, wenn Header und Bibliothek nicht zusammenpassen.
    func testEncoderAcceptsItsHeaders() {
        var config = WebPConfig()
        XCTAssertEqual(WebPConfigInitInternal(&config, WEBP_PRESET_DEFAULT, 85, WEBP_ENCODER_ABI_VERSION), 1)
        XCTAssertEqual(WebPValidateConfig(&config), 1)
        XCTAssertEqual(config.quality, 85)
    }
}
