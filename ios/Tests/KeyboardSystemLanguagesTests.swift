import XCTest
@testable import Tacet

final class KeyboardSystemLanguagesTests: XCTestCase {
    func testEachSystemEntryHasOneFixedLanguageAndUniqueIdentity() {
        XCTAssertEqual(KeyboardLayout.allCases.count, 12)
        XCTAssertEqual(Set(KeyboardLayout.allCases.map(\.extensionIdentifier)).count, 12)
        XCTAssertEqual(Set(KeyboardLayout.allCases.map(\.extensionName)).count, 12)
        XCTAssertEqual(KeyboardLayout.english.extensionIdentifier, "ua.rawira.tacet.ios.keyboard")
        for layout in KeyboardLayout.allCases {
            let suffix = layout.extensionIdentifier.dropFirst("ua.rawira.tacet.ios.".count)
            XCTAssertFalse(suffix.isEmpty)
            XCTAssertFalse(suffix.contains("."), "Apple requires one extension component: \(layout.extensionIdentifier)")
            let info: [String: Any] = ["NSExtension": ["NSExtensionAttributes": ["PrimaryLanguage": layout.speechLocale]]]
            XCTAssertEqual(KeyboardLayout.extensionLayout(in: info), layout)
        }
        XCTAssertEqual(KeyboardLayout.extensionLayout(in: nil), .english)
    }

    func testSystemListMatchesRegisteredIdentitiesWithoutPrefixFalsePositives() {
        let system = ["en_US@sw=QWERTY", "ua.rawira.tacet.ios.keyboard-uk", "ua.rawira.tacet.ios.keyboard-pl"]
        XCTAssertEqual(KeyboardLayout.systemEnabled(in: system), [.ukrainian, .polish])
        XCTAssertEqual(KeyboardLayout.guidanceLayouts(system: system, fallback: [.english]), [.ukrainian, .polish])
        XCTAssertEqual(KeyboardLayout.systemEnabled(in: ["ua.rawira.tacet.ios.keyboard-uk.other", "ua.rawira.tacet.ios.keyboardevil", "ua.rawira.tacet.ios.keyboard.uk"]), [])
        XCTAssertEqual(KeyboardLayout.systemEnabled(in: ["ua.rawira.tacet.ios.keyboard"]), [.english])
        XCTAssertEqual(KeyboardLayout.guidanceLayouts(system: nil, fallback: [.russian]), [.russian])
    }

    func testAppResolvesEachPackFromItsOwnExtension() throws {
        for layout in KeyboardLayout.allCases {
            let resource = layout.usesPinyin
                ? layout.resourceURL("pinyin-zh", withExtension: "txt")
                : KeyboardLexiconIndex.bundledURL(for: layout)
            let url = try XCTUnwrap(resource, layout.rawValue)
            XCTAssertTrue(url.path.contains("/\(layout.extensionName).appex/"), url.path)
        }
    }

    @MainActor
    func testTourCanFinishTypingWithEachIndividuallyEnabledLanguage() async throws {
        let engine = KeyboardCompletionLexicon()
        for layout in KeyboardLayout.allCases {
            let suite = "system-language-tour-" + UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let tour = MobileOnboarding(defaults: defaults)
            tour.configureTyping(layouts: [layout])
            XCTAssertEqual(tour.typingLayout, layout)
            tour.preview(.typing, sample: nil)
            if layout.usesPinyin {
                let url = try XCTUnwrap(layout.resourceURL("pinyin-zh", withExtension: "txt"))
                let dictionary = KeyboardPinyinDictionary(contents: try String(contentsOf: url, encoding: .utf8))
                XCTAssertTrue(dictionary.candidates(for: "nihao").contains(tour.typoPair.correction))
            } else {
                await engine.prepare(layout)
                let word = try XCTUnwrap(KeyboardWord(before: tour.typoSample, after: "", selection: nil))
                let match = await engine.match(for: word, layout: layout)
                let visible = word.options(match.preferred + match.completions + match.corrections).prefix(2)
                XCTAssertTrue(visible.contains(tour.typoPair.correction), "\(layout.rawValue): \(Array(visible))")
            }
            tour.practiceChanged(tour.typoPair.correction + " ")
            XCTAssertTrue(tour.canContinue, layout.rawValue)
        }
    }
}
