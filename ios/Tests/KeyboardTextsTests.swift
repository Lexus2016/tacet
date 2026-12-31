import XCTest
@testable import Tacet

/// 47 texts of the keyboard were in English for everyone but Ukrainian readers until build 134.
/// До збірки 134 47 текстів клавіатури були англійською для всіх, крім українських читачів.
final class KeyboardTextsTests: XCTestCase {
    func testEveryLanguageHasTheSameTexts() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let bundle = plugins.appendingPathComponent("TacetKeyboardUK.appex")
        func keys(_ language: String) throws -> Set<String> {
            let url = bundle.appendingPathComponent("\(language).lproj/Localizable.strings")
            return Set(try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String], language).keys)
        }
        let all = try keys("uk")
        XCTAssertGreaterThan(all.count, 60)
        for language in ["cs", "de", "es", "fr", "hi", "it", "pl", "pt", "ru", "zh-Hans"] {
            XCTAssertEqual(all.subtracting(try keys(language)), [], language)
        }
    }
}
