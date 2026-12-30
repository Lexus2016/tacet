import XCTest
@testable import Tacet

final class KeyboardHistoryTests: XCTestCase {
    /// A text field with the caret at its end; `paragraphOnly` hides earlier paragraphs as many apps do.
    /// Поле з курсором у кінці; `paragraphOnly` приховує попередні абзаци, як багато застосунків.
    private struct Host {
        var text = ""
        var paragraphOnly = false
        var history = KeyboardHistory()
        var before: String {
            paragraphOnly ? String(text.reversed().prefix { !$0.isNewline }.reversed()) : text
        }

        mutating func type(_ word: String) {
            for letter in word { text.append(letter); history.record(.init(inserted: String(letter), kind: .typing)) }
        }
        mutating func erase(_ count: Int) {
            for _ in 0..<count {
                let removed = String(text.removeLast())
                history.record(.init(removed: removed, kind: .deleting, context: String(text.suffix(KeyboardHistory.contextLength))))
            }
        }
        mutating func replace(_ removed: String, with inserted: String) {
            text = String(text.dropLast(removed.count)) + inserted
            history.record(.init(removed: removed, inserted: inserted))
        }
        mutating func undo() -> Bool { apply(history.undo(before: before, hasText: !text.isEmpty)) }
        mutating func redo() -> Bool { apply(history.redo(before: before, hasText: !text.isEmpty)) }
        private mutating func apply(_ move: KeyboardHistory.Move?) -> Bool {
            guard let move else { return false }
            text = String(text.dropLast(move.erase)) + move.insert
            return true
        }
    }

    func testWordsAreStepsInBothDirections() {
        var host = Host()
        host.type("Привіт, як справи")
        for expected in ["Привіт, як ", "Привіт, ", ""] { XCTAssertTrue(host.undo()); XCTAssertEqual(host.text, expected) }
        XCTAssertFalse(host.undo())
        for expected in ["Привіт, ", "Привіт, як ", "Привіт, як справи"] { XCTAssertTrue(host.redo()); XCTAssertEqual(host.text, expected) }
        XCTAssertFalse(host.redo())
    }

    func testEverythingErasedComesBackAtOnce() {
        var host = Host()
        host.type("Дуже важливий текст\nі другий рядок")
        let full = host.text
        host.erase(full.count)
        XCTAssertTrue(host.history.mayHaveEmptiedField)
        XCTAssertTrue(host.undo())
        XCTAssertEqual(host.text, full)
        XCTAssertTrue(host.redo())
        XCTAssertEqual(host.text, "")
    }

    func testReplacementsAreUndoneExactly() {
        var host = Host()
        host.type("Це важлтво")
        host.replace("важлтво", with: "важливо ")
        XCTAssertTrue(host.undo())
        XCTAssertEqual(host.text, "Це важлтво")
        XCTAssertTrue(host.redo())
        XCTAssertEqual(host.text, "Це важливо ")
    }

    func testMultilineTextIsUndoneWhereOnlyTheLastParagraphIsVisible() {
        var host = Host(paragraphOnly: true)
        host.type("один два")
        let typed = host.text
        host.replace(typed, with: "Перший абзац.\n\nДругий абзац.")
        XCTAssertTrue(host.undo())
        XCTAssertEqual(host.text, typed)
        XCTAssertTrue(host.redo())
        XCTAssertEqual(host.text, "Перший абзац.\n\nДругий абзац.")
        // The line break itself: nothing at all is visible before the caret.
        // Сам розрив рядка: перед курсором не видно нічого.
        host.type("\n")
        XCTAssertTrue(host.undo())
        XCTAssertEqual(host.text, "Перший абзац.\n\nДругий абзац.")
    }

    func testNothingChangesWhenTheCaretIsElsewhere() {
        var history = KeyboardHistory()
        history.record(.init(inserted: "слово", kind: .typing))
        XCTAssertNil(history.undo(before: "інше місце", hasText: true))
        XCTAssertNil(history.undo(before: "о", hasText: true))
        XCTAssertNil(history.undo(before: "", hasText: true))
        XCTAssertTrue(history.canUndo)
        // Text erased here must not be put back in another place.
        // Стерте тут не можна повернути в іншому місці.
        history.record(.init(removed: "текст", kind: .deleting, context: "мій "))
        XCTAssertNil(history.undo(before: "зовсім інший ", hasText: true))
        XCTAssertEqual(history.undo(before: "це мій ", hasText: true), .init(erase: 0, insert: "текст"))
    }

    func testNewTypingDropsRedoAndLimitsHold() {
        var host = Host()
        host.type("один два")
        XCTAssertTrue(host.undo())
        host.type("три")
        XCTAssertFalse(host.history.canRedo)
        XCTAssertTrue(host.undo())
        XCTAssertEqual(host.text, "один ")
        for _ in 0..<300 { host.type("а ") }
        XCTAssertLessThanOrEqual(host.history.undoSteps.count, KeyboardHistory.maximumSteps)
    }

    func testAPauseSeparatesPlacesAndForgetsASentMessage() {
        var history = KeyboardHistory()
        history.record(.init(removed: "а", kind: .deleting, context: "перше місце"))
        history.sync(before: "друге місце", hasText: true)
        history.record(.init(removed: "б", kind: .deleting, context: "друге місц"))
        XCTAssertEqual(history.undoSteps.map(\.removed), ["а", "б"])
        // Emptied by the user: kept. Emptied by the app after sending: forgotten.
        // Спорожнив користувач — зберігаємо. Спорожнив застосунок після надсилання — забуваємо.
        history.sync(before: "", hasText: false)
        XCTAssertTrue(history.canUndo)
        history.record(.init(inserted: "привіт", kind: .typing))
        history.sync(before: "", hasText: false)
        XCTAssertFalse(history.canUndo)
    }

    // «Erase all» in an app that shows one paragraph at a time comes back as one step.
    // «Стерти все» в застосунку, що показує по одному абзацу, повертається однією дією.
    func testErasingParagraphByParagraphIsOneStep() {
        var host = Host(paragraphOnly: true)
        host.type("щось")
        host.replace("щось", with: "Перший.\nДругий.\nТретій.")
        let full = host.text
        host.history.seal()
        while !host.text.isEmpty {
            let removed = host.before.isEmpty ? "\n" : host.before
            host.text = String(host.text.dropLast(removed.count))
            host.history.record(.init(removed: removed, kind: .deleting,
                                      context: removed == "\n" ? nil : ""))
        }
        XCTAssertTrue(host.undo())
        XCTAssertEqual(host.text, full)
        XCTAssertTrue(host.redo())
        XCTAssertEqual(host.text, "")
    }
}
