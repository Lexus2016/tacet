import XCTest

/// The sign-in flow, including continuing without an email, is translated into every language the product
/// publishes (the twelve of the website: English is the source text, the others are tables of the app).
/// Вхід, зокрема «продовжити без пошти», перекладено всіма мовами, якими користується продукт
/// (дванадцять мов сайту: англійська — вихідний текст, решта — таблиці застосунку).
final class SignInLocalizationTests: XCTestCase {
    private static let languages = ["uk", "de", "es", "fr", "it", "pl", "pt", "ru", "cs", "hi", "zh-Hans"]

    /// The texts of the technical account (owner, 2026-12-10): each must exist in every language.
    /// Тексти технічного акаунта (власник, 10.12.2026): кожен має бути в кожній мові.
    private static let technicalAccount = [
        "Continue without email",
        "Add email",
        "You are using Tacet without email",
        "Your email is your account ID. There is nothing to register: Tacet sends a six-digit code right away, you enter it, and that is all.",
        "You get the same free minutes on this iPhone. You can add your email later; it is needed to subscribe.",
        "Your free minutes belong to this iPhone only. Add your email to keep your account if you reinstall Tacet or change iPhone, and to subscribe.",
        "Add your email to keep your account if you reinstall Tacet or change iPhone, and to subscribe. The email is only your account ID: a code arrives right away.",
        "Your free minutes on this iPhone are used up. Sign in with your email to subscribe, or keep dictating with Tacet Solo on this iPhone.",
        "Add your email to subscribe. Open Tacet account and sign in with your email.",
        "This iPhone already has a Tacet account. Sign in with your email to continue.",
        "This permanently deletes the Tacet account of this iPhone with its usage and free minutes. This cannot be undone.",
    ]

    private func table(_ language: String) throws -> [String: String] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Localizable", withExtension: "strings",
                                                subdirectory: nil, localization: language), "no table for \(language)")
        return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String], language)
    }

    private func specifiers(_ text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?(?:lld|ld|d|@|f)")
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { String(text[Range($0.range, in: text)!]) }.sorted()
    }

    func testEveryLanguageHasTheTechnicalAccountTexts() throws {
        for language in Self.languages {
            let strings = try table(language)
            for key in Self.technicalAccount {
                let value = try XCTUnwrap(strings[key], "\(language) is missing: \(key)")
                XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, "\(language): \(key)")
                XCTAssertNotEqual(value, key, "\(language) still has the English text of: \(key)")
            }
        }
    }

    func testEveryLanguageCoversTheSameSignInFlow() throws {
        // German is the reference: all other tables must hold at least the keys German translates for the flow.
        // Німецька — еталон: решта таблиць має містити принаймні ті ключі, які німецька перекладає для входу.
        let reference = try table("de")
        let flow = reference.keys.filter { key in Self.technicalAccount.contains(key) || key.contains("sign-in")
            || key.contains("Sign in") || key.contains("code") || key.contains("device") }
        XCTAssertGreaterThan(flow.count, 30)
        for language in Self.languages {
            let strings = try table(language)
            let missing = flow.filter { strings[$0] == nil }
            XCTAssertTrue(missing.isEmpty, "\(language) is missing \(missing.sorted())")
        }
    }

    func testTranslationsKeepTheFormatSpecifiersOfTheSource() throws {
        for language in Self.languages {
            for (key, value) in try table(language) {
                XCTAssertEqual(specifiers(key), specifiers(value), "\(language): \(key)")
            }
        }
    }
}
