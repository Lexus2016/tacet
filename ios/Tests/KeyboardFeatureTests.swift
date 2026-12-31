import XCTest
@testable import Tacet

final class KeyboardFeatureTests: XCTestCase {
    /// Key centres of a layout as the keyboard draws them: ten to twelve keys a row, one row high.
    private func keys(_ layout: KeyboardLayout) -> [Character: KeyboardGlidePath.Point] {
        var result: [Character: KeyboardGlidePath.Point] = [:]
        let rows = layout.letters, width = Double(rows[0].count)
        for (y, row) in rows.enumerated() {
            let edge = y == 2 ? 1 : 0, pitch = width / Double(row.count + 2 * edge)
            for (x, letter) in row.enumerated() { result[letter] = .init(x: (Double(x + edge) + 0.5) * pitch, y: Double(y) + 0.5) }
        }
        return result
    }

    func testASwipeOverTheLettersGivesTheWord() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, word) in [(KeyboardLayout.ukrainian, "привіт"), (.ukrainian, "сьогодні"), (.russian, "спасибо"), (.english, "keyboard")] {
            await engine.prepare(layout)
            let centres = keys(layout)
            let path = try XCTUnwrap(KeyboardGlidePath(points: word.compactMap { centres[$0] }, keys: centres))
            let words = await engine.words(along: path, after: nil, clause: [], layout: layout)
            XCTAssertEqual(words.first, word, "\(words)")
        }
        await engine.release()
    }

    func testMixedLanguagesAreNotCorrected() async throws {
        let engine = KeyboardCompletionLexicon()
        let word = try XCTUnwrap(KeyboardWord(before: "спасибо", after: "", selection: nil))
        await engine.setCompanions([.russian])
        await engine.prepare(.ukrainian)
        let mixed = await engine.match(for: word, layout: .ukrainian)
        XCTAssertTrue(mixed.known)
        XCTAssertNil(mixed.autocorrection(for: word))
        XCTAssertEqual(KeyboardOptions.companions(of: .ukrainian, among: [.ukrainian, .russian, .english, .hindi]), [.russian])
        XCTAssertEqual(KeyboardOptions.companions(of: .english, among: [.ukrainian, .german, .french, .polish]), [.german, .french])
        await engine.release()
    }

    func testClipboardKeepsPinnedAndForgetsOldAndCodes() {
        let now = Date()
        var clipboard = KeyboardClipboard()
        clipboard.add("123 456", now: now)
        XCTAssertTrue(clipboard.items.isEmpty)
        clipboard.add("старе", now: now.addingTimeInterval(-90_000))
        XCTAssertTrue(clipboard.pruned(now: now).items.isEmpty)
        clipboard.items = [.init(text: "адреса", date: now.addingTimeInterval(-900_000), pinned: true)]
        for index in 0..<50 { clipboard.add("текст \(index)", now: now) }
        XCTAssertEqual(clipboard.items.count, KeyboardClipboard.maximumItems)
        XCTAssertEqual(clipboard.ordered.first?.text, "адреса")
        XCTAssertEqual(clipboard.ordered[1].text, "текст 49")
        clipboard.add("текст 40", now: now)
        XCTAssertEqual(clipboard.items.filter { $0.text == "текст 40" }.count, 1)
    }

    func testHeldSymbolsAndOlderSettings() throws {
        func row(_ number: Int, _ layout: KeyboardLayout) -> String {
            layout.letters[number].indices.enumerated().compactMap {
                KeyboardHeldSymbols.symbol(row: number, index: $0.offset, layout: layout, digits: true)
            }.joined()
        }
        // The owner's Mac layouts: Ukrainian, Russian – PC and U.S. / Розкладки Mac власника.
        XCTAssertEqual(row(0, .ukrainian), "1234567890-=")
        XCTAssertEqual(row(1, .ukrainian), "!\"№;%:?*()_")
        XCTAssertEqual(row(1, .russian), "!\"№;%:?*()_")
        XCTAssertEqual(row(1, .english), "!@#$%^&*(")
        XCTAssertTrue(KeyboardHeldSymbols.options(for: "l", layout: .english, symbol: "(").contains(")"))
        XCTAssertNil(KeyboardHeldSymbols.symbol(row: 0, index: 0, layout: .english, digits: false))
        XCTAssertTrue(KeyboardHeldSymbols.options(for: "е", layout: .ukrainian, symbol: "5").contains("ё"))
        let old = try JSONDecoder().decode(KeyboardOptions.self, from: Data(#"{"numberRow":true}"#.utf8))
        XCTAssertTrue(old.numberRow && old.glide && old.dictatesInPlace)
        XCTAssertFalse(old.clipboardHistory || old.mixesLanguages)
    }

    /// The keyboard may dictate alone only with every agreement in place.
    /// Клавіатура диктує сама лише за всіх наданих згод.
    func testVoiceGrantNeedsEveryAgreement() {
        func grant(_ token: String?, _ consent: Bool, _ tour: Bool, _ microphone: Bool) -> DictationBridge.VoiceGrant? {
            MobileVoiceGrant.make(token: token, consent: consent, tourComplete: tour, microphone: microphone, translates: true)
        }
        XCTAssertEqual(grant("t", true, true, true)?.token, "t")
        for refused in [grant(nil, true, true, true), grant("t", false, true, true), grant("t", true, false, true), grant("t", true, true, false)] {
            XCTAssertNil(refused)
        }
    }
}
