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

    /// Energy: a quiet keyboard looks around rarely, a waiting one often. / Енергія: у спокої зрідка, в очікуванні часто.
    func testIdleKeyboardSlowsDown() {
        func pace(_ seconds: Int, app: Bool = false, own: Bool = false) -> Duration {
            KeyboardIdlePace.interval(sinceActivity: .seconds(seconds), awaitsApp: app, inPlace: own)
        }
        XCTAssertEqual([pace(0), pace(5), pace(30), pace(300)], [.milliseconds(200), .milliseconds(500), .seconds(1), .seconds(2)])
        XCTAssertEqual(pace(300, app: true), .milliseconds(160))
        XCTAssertEqual(pace(300, own: true), .milliseconds(500))
    }

    func testASignalReachesTheOtherSide() async {
        let heard = expectation(description: "signal")
        let signal = BridgeSignal(.command) { heard.fulfill() }
        BridgeSignal.post(.command)
        await fulfillment(of: [heard], timeout: 2)
        withExtendedLifetime(signal) {}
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
        func held(_ letter: Character, _ layout: KeyboardLayout) -> String {
            for (row, letters) in layout.letters.enumerated() {
                if let place = Array(letters).firstIndex(of: letter) {
                    return KeyboardHeldSymbols.options(for: letter, layout: layout, symbols:
                        KeyboardHeldSymbols.symbols(row: row, index: place, layout: layout, digits: true)).joined()
                }
            }
            return ""
        }
        // The signs of the Mac key in the same place. / Знаки клавіші Mac на тому самому місці.
        for (letter, signs) in ["й": "1!~`", "ц": "2\"@", "у": "3№#", "к": "4;$₴", "е": "5%ёэ", "н": "6:^", "г": "ґ7?&", "ш": "8*", "щ": "9(",
                                "з": "0)-+", "х": "-_[{=+]}\\|", "ж": ";:", "є": "'\"’«»", "б": ",.<", "ю": ".,>/?", "і": "ї", "ь": "ъ",
                                "ф": "", "в": "", "а": ""] as [Character: String] {
            XCTAssertEqual(held(letter, .ukrainian), signs, String(letter))
        }
        XCTAssertEqual(held("э", .russian), "'\"’«»")
        XCTAssertEqual(held("ю", .russian), ".,>/?")
        // Letters without a key of their own come first on their pair. / Літери без власної клавіші — перші на своїй парі.
        XCTAssertEqual(held("е", .russian), "ё5%є")
        XCTAssertEqual(held("ь", .russian), "ъ")
        for layout in [KeyboardLayout.ukrainian, .russian] {
            for (letter, hidden) in layout.paired {
                XCTAssertTrue(layout.letters.joined().contains(letter))
                XCTAssertFalse(layout.letters.joined().contains(hidden))
                // Also with the signs switched off. / Також із вимкненими знаками.
                XCTAssertEqual(KeyboardHeldSymbols.options(for: letter, layout: layout, symbols: []).first, String(hidden))
            }
        }
        XCTAssertEqual(held("w", .english), "2@")
        XCTAssertEqual(held("p", .english), "0)-+_[{=]}\\|")
        XCTAssertEqual(held("l", .english), ";:'\"’«»")
        XCTAssertEqual(held("m", .english), ",.<>/?")
        XCTAssertEqual(KeyboardHeldSymbols.options(forDigit: "0", layout: .ukrainian).joined(), ")-+=_°")
        XCTAssertEqual(KeyboardHeldSymbols.options(forDigit: "1", layout: .ukrainian).joined(), "!")
        XCTAssertEqual(held("a", .english), "")
        XCTAssertTrue(KeyboardHeldSymbols.symbols(row: 0, index: 0, layout: .english, digits: false).isEmpty)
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
