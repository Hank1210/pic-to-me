import XCTest
@testable import PicToMeApp

@MainActor
final class LocalizationTests: XCTestCase {
    private let suite = "PicToMeLocalizationTests"
    private var defaults: UserDefaults!
    private var before = AppLanguage.en

    override func setUp() async throws {
        before = Localization.current
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        Localization.current = before
    }

    func testOtherLanguagesUseEnglish() {
        XCTAssertEqual(AppLanguage.preferred(["de-AT", "en"]), .de)
        XCTAssertEqual(AppLanguage.preferred(["en-GB", "de"]), .en)
        XCTAssertEqual(AppLanguage.preferred(["fr-FR", "de"]), .en)
        XCTAssertEqual(AppLanguage.preferred([]), .en)
    }

    func testChoiceAppliesAtOnceAndAfterRestart() {
        let model = ImageModel(defaults: defaults)
        XCTAssertNil(model.language)
        for (language, title) in [(AppLanguage.en, "Rename"), (.de, "Umbenennen")] {
            model.language = language
            XCTAssertEqual(ImageTask.rename.title, title)
            XCTAssertEqual(ImageModel.noImagesMessage.hasPrefix("This"), language == .en)
            Localization.current = language == .en ? .de : .en
            XCTAssertEqual(ImageModel(defaults: defaults).language, language)
            XCTAssertEqual(Localization.current, language)
            XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), [language.rawValue])
        }
        model.language = nil
        XCTAssertNil(ImageModel(defaults: defaults).language)
        XCTAssertNil(defaults.persistentDomain(forName: suite)?["AppleLanguages"])
    }
}
