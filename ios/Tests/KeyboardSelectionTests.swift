import XCTest
@testable import Tacet

/// What iOS really told the keyboard about these selections (measured in the simulator, 2026-12-31).
/// Те, що iOS насправді сказала клавіатурі про ці виділення.
final class KeyboardSelectionTests: XCTestCase {
    private let message = "Андрюха, привіт. Хочу привітати тебе з наступаючим Новим роком. Нехай усе складеться так, як ти хочеш. Дякую тобі, Андрюха. З наступаючим!"

    func testTheCopiedTextMustBeTheSelectedOne() {
        XCTAssertTrue(KeyboardSelection.isWhole(message, of: "Андрюха, привіт.  З наступаючим!"))
        XCTAssertTrue(KeyboardSelection.isWhole("перший рядок тут\nдругий\nтретій рядок тут", of: "перший рядок тут  третій рядок тут"))
        XCTAssertTrue(KeyboardSelection.isWhole("今天见面讨论计划。请大家准时到达。祝你们新年快乐。", of: "今天见面讨论计划  祝你们新年快乐。"))
        XCTAssertTrue(KeyboardSelection.isWhole("Два  пробіли. Тут.", of: "Два  пробіли. Тут."))
        for wrong in ["Андрюха, привіт.", "З наступаючим!", "Зовсім інший текст. Ще один. І ще.", ""] {
            XCTAssertFalse(KeyboardSelection.isWhole(wrong, of: "Андрюха, привіт.  З наступаючим!"), wrong)
        }
    }

    func testEdgesOfTheSelectionStay() {
        XCTAssertEqual(KeyboardSelection.keepingEdges(of: " текст. \n\n", in: "text.\n"), " text. \n\n")
        XCTAssertEqual(KeyboardSelection.keepingEdges(of: "текст", in: ""), "")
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
