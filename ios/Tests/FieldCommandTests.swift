import XCTest
@testable import Tacet

final class FieldCommandTests: XCTestCase {
    func testOnlyAClearAnswerMakesACommand() {
        XCTAssertTrue(FieldCommand.isCommandAnswer("COMMAND"))
        XCTAssertTrue(FieldCommand.isCommandAnswer(" command.\n"))
        for answer in ["DICTATION", "", "This is a COMMAND", "COMMAND or DICTATION"] {
            XCTAssertFalse(FieldCommand.isCommandAnswer(answer), answer)
        }
    }

    func testLongSpeechIsNotAskedAbout() {
        XCTAssertTrue(FieldCommand.isCandidate("перепиши простіше, додай емодзі"))
        XCTAssertFalse(FieldCommand.isCandidate("  "))
        XCTAssertFalse(FieldCommand.isCandidate(Array(repeating: "слово", count: 41).joined(separator: " ")))
    }

    func testAFieldThatLooksEmptyKeepsOnlyWholeFieldSteps() {
        var history = KeyboardHistory()
        history.record(.init(inserted: "Dictated.", kind: .single))
        history.record(.init(removed: "Dictated.", inserted: "New.", kind: .whole))
        history.sync(before: "", hasText: false)
        XCTAssertEqual(history.undoSteps.map(\.kind), [.whole])
        history.moveWhole(back: true)
        history.sync(before: "", hasText: false)
        XCTAssertTrue(history.canRedo)
        var typed = KeyboardHistory()
        typed.record(.init(inserted: "a", kind: .typing))
        typed.sync(before: "", hasText: false)
        XCTAssertFalse(typed.canUndo)
    }

    func testAWholeFieldStepMovesBetweenTheLists() {
        var history = KeyboardHistory()
        history.record(.init(removed: "old\ntext", inserted: "new", kind: .whole))
        history.record(.init(removed: "new", inserted: "newer", kind: .whole))
        XCTAssertEqual(history.undoSteps.count, 2)
        history.moveWhole(back: true)
        XCTAssertEqual(history.undoSteps.count, 1)
        XCTAssertEqual(history.redoSteps.last?.inserted, "newer")
        history.moveWhole(back: false)
        XCTAssertEqual(history.undoSteps.count, 2)
        XCTAssertFalse(history.canRedo)
    }
}
