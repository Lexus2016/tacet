import XCTest
@testable import Tacet

final class KeyboardSpacingTests: XCTestCase {
    /// Types keys one by one the way the keyboard does. «␣» is a space typed by hand.
    /// Набирає клавіші по одній так, як клавіатура. «␣» — пробіл, набраний уручну.
    private func typed(_ keys: String, french: Bool = false) -> String {
        var text = "", automatic = false
        for key in keys {
            if key == "␣" {
                if automatic { automatic = false } else { text += " " }
                continue
            }
            let plan = KeyboardSpacing.plan(for: String(key), before: text, after: "", automatic: automatic, spacedMarks: french)
            text = String(text.dropLast(plan.erase)) + plan.insert
            automatic = plan.addsSpace
        }
        return text
    }

    func testAMarkBringsItsSpace() {
        XCTAssertEqual(typed("так,ні.добре?ні!ось:це;усе"), "так, ні. добре? ні! ось: це; усе")
        // The habit of typing the space stays harmless. / Звичка самому тиснути пробіл не шкодить.
        XCTAssertEqual(typed("так,␣ні.␣добре"), "так, ні. добре")
        XCTAssertEqual(typed("так␣,ні␣!"), "так, ні! ")
    }

    func testMarksInARowStayTogether() {
        XCTAssertEqual(typed("що?!"), "що?! ")
        XCTAssertEqual(typed("ну...добре"), "ну... добре")
        XCTAssertEqual(typed("привіт:)"), "привіт:)")
        XCTAssertEqual(typed("(так.)"), "(так.)")
        XCTAssertEqual(typed("\"так.\""), "\"так.\"")
        XCTAssertEqual(typed("«так!»,він"), "«так!», він")
        XCTAssertEqual(typed("він:\"так"), "він: \"так")
    }

    func testNumbersAddressesAndSmilesAreLeftAlone() {
        for text in ["3.14", "12:30", "1,5", ":)", ".5", "https://site.com/a,b", "www.site.com", "me@site.com"] {
            XCTAssertEqual(typed(text), text)
        }
        XCTAssertEqual(typed("уже␣25!"), "уже 25! ")
        XCTAssertEqual(typed("quoi␣?", french: true), "quoi ? ")
    }

    func testInsideASentenceNoSecondSpaceAppears() {
        XCTAssertEqual(KeyboardSpacing.plan(for: ",", before: "так", after: " ні", automatic: false), .init(insert: ","))
        XCTAssertEqual(KeyboardSpacing.plan(for: ",", before: "так", after: "ні", automatic: false), .init(insert: ", ", addsSpace: true))
        XCTAssertEqual(KeyboardSpacing.plan(for: ",", before: "так", after: ")", automatic: false), .init(insert: ","))
    }

    func testDictationDoesNotStickToTheText() {
        XCTAssertEqual(KeyboardSpacing.joined("Друге.", before: "Перше.", after: ""), " Друге.")
        XCTAssertEqual(KeyboardSpacing.joined("друге", before: "перше ", after: "третє"), "друге ")
        XCTAssertEqual(KeyboardSpacing.joined("друге", before: "(", after: ")"), "друге")
        XCTAssertEqual(KeyboardSpacing.joined("друге", before: "", after: ""), "друге")
    }

    func testDoubleCapital() {
        XCTAssertEqual(KeyboardSpacing.withoutDoubleCapital("ПРивіт"), "Привіт")
        for word in ["США", "Привіт", "ПРИВІТ", "ІДшка1", "ТВі", "iPhone"] { XCTAssertNil(KeyboardSpacing.withoutDoubleCapital(word), word) }
    }

    func testOldSettingsKeepTheSpaceOn() throws {
        XCTAssertTrue(try JSONDecoder().decode(KeyboardOptions.self, from: Data("{}".utf8)).smartSpacing)
    }

    func testAHyphenBetweenWordsIsADash() {
        for text in ["слово -", "так, -", "«він» -"] { XCTAssertTrue(KeyboardSpacing.isDash(text), text) }
        for text in ["-", "рядок\n-", "рядок\n -", "5 -", "будь-", "слово --", "слово  -"] { XCTAssertFalse(KeyboardSpacing.isDash(text), text) }
    }

    func testQuotesGoAroundTheSelection() {
        XCTAssertEqual(KeyboardSpacing.wrapped("слово", in: "«", layout: .ukrainian), "«слово»")
        XCTAssertEqual(KeyboardSpacing.wrapped(" два слова ", in: ")", layout: .ukrainian), " (два слова) ")
        XCTAssertEqual(KeyboardSpacing.wrapped("wort", in: "„", layout: .german), "„wort“")
        XCTAssertEqual(KeyboardSpacing.wrapped("słowo", in: "„", layout: .polish), "„słowo”")
        XCTAssertNil(KeyboardSpacing.wrapped("слово", in: ",", layout: .ukrainian))
        XCTAssertNil(KeyboardSpacing.wrapped("  ", in: "«", layout: .ukrainian))
    }
}
