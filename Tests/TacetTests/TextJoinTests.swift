import XCTest
@testable import Tacet

final class TextJoinTests: XCTestCase {
    func testDictationsDoNotStickTogether() {
        XCTAssertEqual(TextJoin.joined("Друге.", before: ".", after: nil, language: "uk"), " Друге.")
        XCTAssertEqual(TextJoin.joined("друге", before: "е", after: "т", language: "uk"), " друге ")
        for (before, after) in [(nil, nil), (" ", " "), ("\n", nil), ("(", ")"), ("«", "»")] as [(Character?, Character?)] {
            XCTAssertEqual(TextJoin.joined("друге", before: before, after: after, language: "uk"), "друге")
        }
        XCTAssertEqual(TextJoin.joined(", і далі", before: "е", after: nil, language: "uk"), ", і далі")
        XCTAssertEqual(TextJoin.joined("第二句", before: "。", after: nil, language: "zh"), "第二句")
    }

    func testEdgesOfTheSelectionStay() {
        XCTAssertEqual(TextJoin.keepingEdges(of: "  привт\n\n", in: "привіт"), "  привіт\n\n")
        XCTAssertEqual(TextJoin.keepingEdges(of: "привт", in: "привіт\n"), "привіт")
        XCTAssertTrue(TextJoin.same("так\n", "так"))
    }

    func testTheFixIsPaidAndNeverTranslates() {
        XCTAssertFalse(TextFix.isIncluded(in: "free"))
        XCTAssertFalse(TextFix.isIncluded(in: "paused"))
        XCTAssertTrue(TextFix.isIncluded(in: "10"))
        XCTAssertTrue(TextFix.instruction.contains("Do not translate"))
    }

    func testHistoryKeepsTheTextBeforeTheChange() throws {
        // Never in the real history. / Ніколи не в справжній історії.
        try XCTSkipIf(ProcessInfo.processInfo.environment["TACET_SUPPORT_DIR"] == nil, "Set TACET_SUPPORT_DIR to a temporary folder")
        let store = HistoryStore.shared
        let entry = store.insert(text: "привіт", rawText: nil, engine: nil, language: nil, duration: 0, latency: 0, appName: nil,
                                 audioPath: nil, status: .ok, cleanupEngine: nil, original: "привт")
        defer { _ = store.delete(id: entry.id) }
        XCTAssertEqual(store.entry(id: entry.id)?.original, "привт")
        XCTAssertTrue(try XCTUnwrap(store.entry(id: entry.id)).matches("ПРИВТ"))
    }

    func testAnswersThatLostTextAreRefused() {
        let text = String(repeating: "слово ", count: 40)
        XCTAssertTrue(TextFix.isPlausible(text + "і ще", for: text))
        XCTAssertFalse(TextFix.isPlausible(String(text.prefix(100)), for: text))
        XCTAssertTrue(TextFix.isPlausible("Так.", for: "тк"))
        XCTAssertTrue(TextFix.hasAttachments("фото \u{FFFC} тут"))
        XCTAssertFalse(TextFix.hasAttachments(text))
    }

    // Owner, 2026-12-31: «e-e» stayed after the fix button and in translated dictation.
    // Власник: «е-е» лишалося після кнопки виправлення та в перекладеному диктуванні.
    func testTheFixRemovesHesitationSounds() {
        XCTAssertTrue(TextFix.instruction.contains(SpeechFillers.rule))
        let spoken = "Ну, е-е, я хотів, е, сказати, е-е, що завтра, а-а, зустріч, ем, у четвер."
        XCTAssertTrue(TextFix.isPlausible("Я хотів сказати, що завтра зустріч у четвер.", for: spoken))
    }
}
