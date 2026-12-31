import XCTest
@testable import Tacet

/// What iOS really told the keyboard about these selections (measured in the simulator, 2026-12-31).
/// Те, що iOS насправді сказала клавіатурі про ці виділення.
final class KeyboardSelectionTests: XCTestCase {
    private let message = "Андрюха, привіт. Хочу привітати тебе з наступаючим Новим роком. Нехай усе складеться так, як ти хочеш. Дякую тобі, Андрюха. З наступаючим!"

    private func located(_ selected: String, _ before: String?, _ after: String?, in whole: String) -> String? {
        KeyboardSelection.locate(selected, before: before, after: after, in: whole).map { String(whole[$0]) }
    }

    func testTheCutSelectionIsFoundWhole() {
        XCTAssertEqual(located("Андрюха, привіт.  З наступаючим!", nil, nil, in: message), message)
        XCTAssertEqual(located("привіт.  З нас", "Андрюха, ", "тупаючим!", in: message),
                       String(message.dropFirst(9).dropLast(9)))
        let paragraphs = "Перший абзац тут. Ще речення.\n\nДругий абзац. І тут.\nТретій абзац з реченням. Кінець."
        XCTAssertEqual(located("Перший абзац тут.  Кінець.", nil, nil, in: paragraphs), paragraphs)
        // Lines without punctuation come back joined by two spaces too. / Рядки без розділових знаків теж.
        let lines = "перший рядок тут\nдругий рядок тут\nтретій рядок тут"
        XCTAssertEqual(located("перший рядок тут  третій рядок тут", nil, nil, in: lines), lines)
        // Chinese loses the first sentence's full stop. / Китайська губить крапку першого речення.
        let chinese = "今天见面讨论计划。请大家准时到达。祝你们新年快乐。"
        XCTAssertEqual(located("今天见面讨论计划  祝你们新年快乐。", nil, nil, in: chinese), chinese)
    }

    func testAnUncertainPlaceChangesNothing() {
        let twice = "Привіт. Як справи. Бувай. Привіт. Як справи. Бувай."
        XCTAssertNil(located("Привіт.  Бувай.", nil, nil, in: twice))
        XCTAssertNil(located("Добрий день.  Бувай.", nil, nil, in: message))
        XCTAssertNil(located("Привіт.  Бувай.", "інший текст ", nil, in: twice))
    }

    func testOnlyASingleSentenceIsSurelyWhole() {
        for text in ["слово", "кілька слів без крапки", "Одне речення.", "  З крапкою в кінці!  ", "версія 3.14 готова", "«Так.»"] {
            XCTAssertFalse(KeyboardSelection.mayBeCut(text), text)
        }
        for text in ["Так. Ні.", "рядок\nдругий", "один  два", "Що?! Нічого", "«Так.» Сказав", "我们见面。请准时"] {
            XCTAssertTrue(KeyboardSelection.mayBeCut(text), text)
        }
    }
}
