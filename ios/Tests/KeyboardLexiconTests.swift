import XCTest
@testable import Tacet

/// The first suggestion on the bar: after the quoted typed text when it is shown, otherwise the first slot.
/// Перша підказка на панелі: після набраного тексту в лапках, якщо він показаний, інакше перше місце.
func firstSuggestion(_ choices: [String], for word: KeyboardWord) -> String? {
    !word.text.isEmpty && choices.first == word.text ? choices.dropFirst().first : choices.first
}

final class KeyboardLexiconTests: XCTestCase {
    // The compact table must answer exactly as the JSON it is read from, for every bundled language.
    // Компактна таблиця має відповідати точно так, як JSON, з якого її прочитано, для кожної мови.
    func testContextTableMatchesItsJSON() throws {
        struct Stored: Decodable { let word: String; let count: Int }
        for layout in KeyboardLayout.allCases where !layout.usesPinyin {
            let url = try XCTUnwrap(layout.resourceURL("context-\(layout.rawValue)", withExtension: "json"), layout.rawValue)
            let data = try Data(contentsOf: url)
            let expected = try JSONDecoder().decode([String: [Stored]].self, from: data)
            let table = try XCTUnwrap(KeyboardContextTable(json: data), layout.rawValue)
            XCTAssertEqual(table.pairCount, expected.values.reduce(0) { $0 + $1.count }, layout.rawValue)
            for (key, values) in expected {
                let entries = try XCTUnwrap(table[key], "\(layout.rawValue) \(key)")
                XCTAssertEqual(entries.map(\.word), values.map(\.word), key)
                XCTAssertEqual(entries.map(\.count), values.map(\.count), key)
                if let last = values.last { XCTAssertEqual(table.count(after: key, of: last.word), last.count, key) }
            }
            XCTAssertNil(table["\u{10FFFF}"])
            XCTAssertNil(table.count(after: expected.keys.first ?? "", of: "\u{10FFFF}"))
        }
        // Anything the fast reader does not expect falls back to the decoder instead of guessing.
        // Усе, чого швидкий читач не очікує, повертає nil, а не вгадується.
        XCTAssertNil(KeyboardContextTable(json: Data(#"{"a":[{"count":1,"word":"b\"c"}]}"#.utf8)))
        XCTAssertNil(KeyboardContextTable(json: Data(#"{"b":[],"a":[]}"#.utf8)))
        XCTAssertEqual(KeyboardContextTable(["я": [.init(word: "хочу", count: 3)]])["я"]?.first?.word, "хочу")
    }

    func testSuggestionsAfterWordJoinersAndInsideDevanagariClusters() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, before, expected) in [(KeyboardLayout.ukrainian, "зв’", "зв’язок"),
                                             (.russian, "кто-", "кто-то"), (.hindi, "के बारे म", "में")] {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: before, after: "", selection: nil))
            let match = await engine.match(for: word, layout: layout)
            // With three or more continuations the strip shows them without the typed beginning.
            // За трьох і більше продовжень смуга показує їх без набраного початку.
            XCTAssertTrue(match.choices(for: word).contains(expected), before)
            if word.endsInJoiner { XCTAssertTrue(match.corrections.isEmpty) }
        }
        XCTAssertNil(KeyboardWord(before: "-", after: "", selection: nil))
        XCTAssertNil(KeyboardWord(before: "yes--", after: "", selection: nil))
    }

    func testCommonCorrectionRemainsVisibleBesideRarePrefixCompletions() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.english)
        let word = try XCTUnwrap(KeyboardWord(before: "workd", after: "", selection: nil))
        let match = await engine.match(for: word, layout: .english)
        XCTAssertEqual(match.choices(for: word), ["workd", "workday", "world"])
    }

    func testPhraseCompletionRemainsVisibleWhenEditingWithFollowingText() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, preceding, prefix, expected) in [
            (KeyboardLayout.russian, "Пойду ", "прогу", "прогуляюсь"),
            (.russian, "Пойду на ", "прогу", "прогулку"),
            (.ukrainian, "Піду ", "прогу", "прогулятися"),
            (.english, "He is ", "wal", "walking")
        ] {
            await engine.prepare(layout)
            for position in 0...prefix.count {
                let word = try XCTUnwrap(KeyboardWord(before: preceding + prefix.prefix(position),
                                                     after: prefix.dropFirst(position) + " tomorrow", selection: nil))
                let match = await engine.match(for: word, layout: layout)
                let choices = match.choices(for: word, checkerWords: ["irrelevant"], checkerMisspelled: true)
                XCTAssertEqual(choices.dropFirst().first, expected)
                XCTAssertEqual(choices.last, match.corrections.first)
                XCTAssertEqual(word.replacement(expected), expected)
            }
            let selected = try XCTUnwrap(KeyboardWord(before: preceding, after: " tomorrow", selection: prefix))
            let match = await engine.match(for: selected, layout: layout)
            XCTAssertEqual(firstSuggestion(match.choices(for: selected), for: selected), expected)
        }
    }

    func testPhraseSlotPreservesShortcutPriorityAndOrdinaryCorrections() throws {
        let word = try XCTUnwrap(KeyboardWord(before: "Пойду прогу", after: " завтра", selection: nil))
        let match = KeyboardCompletionLexicon.Match(known: false, completions: ["прогуляюсь", "прогулки"],
            corrections: ["прошу", "прощу"], preferred: ["My phrase"], contextualCompletion: "прогуляюсь")
        XCTAssertEqual(match.choices(for: word), ["прогу", "My phrase", "прогуляюсь"])
        let ordinary = KeyboardCompletionLexicon.Match(known: false, completions: ["прогулки"],
            corrections: ["прошу", "прощу"])
        XCTAssertEqual(ordinary.choices(for: word), ["прогу", "прошу", "прощу"])
    }

    func testPhraseFormsDistinguishVerbsFromNounsAndLongerContexts() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, before, expected) in [
            (KeyboardLayout.russian, "Пойду прогу", "прогуляюсь"),
            (.russian, "Я пойду на прогу", "прогулку"),
            (.russian, "Вернулся с прогу", "прогулки"),
            (.russian, "Хочу прогу", "прогуляться"),
            (.ukrainian, "Піду прогу", "прогулятися"),
            (.ukrainian, "Піду на прогу", "прогулянку"),
            (.ukrainian, "Повернувся з прогу", "прогулянки"),
            (.english, "He is wal", "walking"), (.english, "a long wal", "walk")
        ] {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: before, after: "", selection: nil))
            let result = await engine.match(for: word, layout: layout)
            XCTAssertEqual(firstSuggestion(result.choices(for: word), for: word), expected, before)
        }
        await engine.prepare(.russian)
        let unhinted = try XCTUnwrap(KeyboardWord(before: "прогу", after: "", selection: nil))
        let boundary = try XCTUnwrap(KeyboardWord(before: "Пойду. прогу", after: "", selection: nil))
        let plain = await engine.match(for: unhinted, layout: .russian)
        let stopped = await engine.match(for: boundary, layout: .russian)
        XCTAssertEqual(plain.completions, stopped.completions)
        let known = try XCTUnwrap(KeyboardWord(before: "Пойду прогулки", after: "", selection: nil))
        let protected = await engine.match(for: known, layout: .russian)
        XCTAssertTrue(protected.known)
        XCTAssertTrue(protected.corrections.isEmpty)
        XCTAssertEqual(protected.choices(for: known).first, "прогулки")
    }

    func testTwoWordContextPredictsAtBoundaryAndInsideWord() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, before, expected) in [(KeyboardLayout.ukrainian, "після довгої ", "прогулянки"),
                                          (.russian, "после долгой ", "прогулки"),
                                          (.ukrainian, "у звʼязку з ц", "цим"),
                                          (.russian, "в связи с э", "этим")] {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: before, after: "", selection: nil))
            let match = await engine.match(for: word, layout: layout)
            let choices = match.choices(for: word)
            XCTAssertEqual(firstSuggestion(choices, for: word), expected)
        }
    }

    func testBoundedEditSearchRetainsTwoChangesAndLongWords() throws {
        let long = String(repeating: "а", count: 48)
        let index = try XCTUnwrap(KeyboardLexiconIndex.personal(["абвгде": 5000, long: 4000]))
        for (typed, expected, distance) in [("абгвд", "абвгде", 2), ("хабвгдех", "абвгде", 2),
                                           (String(long.dropLast(2)), long, 2)] {
            let candidate = try XCTUnwrap(index.corrections(for: typed).first { $0.word == expected })
            XCTAssertEqual(candidate.distance, distance)
        }
        // Two changes are searched from four typed letters on; a three-letter word stays at one.
        // Дві правки шукаємо від чотирьох набраних літер; слово з трьох літер лишається на одній.
        let short = try XCTUnwrap(KeyboardLexiconIndex.personal(["abcde": 5000]))
        XCTAssertEqual(short.corrections(for: "abxe").first { $0.word == "abcde" }?.distance, 2)
        XCTAssertNil(short.corrections(for: "abe").first { $0.word == "abcde" })
    }

    private func index(_ layout: KeyboardLayout) throws -> KeyboardLexiconIndex {
        try KeyboardLexiconIndex(url: XCTUnwrap(KeyboardLexiconIndex.bundledURL(for: layout)))
    }

    func testAllAlphabeticPacksLoadWithSubstantiallyBroaderCoverage() throws {
        for language in KeyboardLayout.allCases where !language.usesPinyin {
            let pack = try index(language)
            XCTAssertGreaterThan(pack.wordCount, 15_000, language.rawValue)
        }
        let ukrainian = try index(.ukrainian)
        for word in ["клавіатура", "налаштування", "диктування", "розпізнавання", "підключення", "п'ятниця", "п’ятниця"] {
            XCTAssertTrue(ukrainian.contains(word), word)
        }
        XCTAssertFalse(ukrainian.contains("клавиатура"))
    }

    func testIndexedCorrectionHandlesTranspositionApostrophesAndCase() throws {
        let english = try index(.english)
        XCTAssertEqual(english.candidate(for: "WORLD")?.word, "world")
        XCTAssertGreaterThan(try XCTUnwrap(english.candidate(for: "world")?.frequency), 0)
        XCTAssertNil(english.candidate(for: "tacetunlistedfixture"))
        XCTAssertEqual(english.corrections(for: "teh").first?.word, "the")
        XCTAssertTrue(english.corrections(for: "accomodation").prefix(2).contains { $0.word == "accommodation" })
        let ukrainian = try index(.ukrainian)
        XCTAssertTrue(ukrainian.corrections(for: "приввіт").prefix(2).contains { $0.word == "привіт" })
        let typed = try XCTUnwrap(KeyboardWord(before: "ПРИВВІТ", after: "", selection: nil))
        XCTAssertEqual(typed.matchingCase("привіт"), "ПРИВІТ")
        let upper = try XCTUnwrap(KeyboardWord(before: "ACCOM", after: "", selection: nil))
        XCTAssertEqual(upper.completions(["accommodation"]), ["ACCOMMODATION"])
        XCTAssertFalse(ukrainian.completions(for: "п’ят").isEmpty)
        XCTAssertTrue(english.corrections(for: "a").isEmpty)
        XCTAssertTrue(english.corrections(for: String(repeating: "a", count: 49)).isEmpty)
    }

    func testCorruptAndTruncatedPacksFailWithoutReadingOutsideData() throws {
        XCTAssertThrowsError(try KeyboardLexiconIndex(data: Data()))
        let url = try XCTUnwrap(KeyboardLexiconIndex.bundledURL(for: .english))
        let original = try Data(contentsOf: url)
        XCTAssertThrowsError(try KeyboardLexiconIndex(data: original.prefix(31)))
        var damaged = original
        damaged.replaceSubrange(8..<12, with: [255, 255, 255, 255])
        XCTAssertThrowsError(try KeyboardLexiconIndex(data: damaged))
        damaged = original
        damaged[0] = 0
        XCTAssertThrowsError(try KeyboardLexiconIndex(data: damaged))
        damaged = original
        damaged.replaceSubrange(36..<44, with: Array(repeating: UInt8(0), count: 8))
        let cyclic = try KeyboardLexiconIndex(data: damaged)
        XCTAssertTrue(cyclic.completions(for: "", limit: 1).isEmpty)
        XCTAssertTrue(cyclic.corrections(for: "hello").isEmpty)
    }

    func testContextStartsAfterWordBoundariesAndStopsAtSentenceBoundaries() throws {
        let next = try XCTUnwrap(KeyboardWord(before: "Доброго ", after: "", selection: nil))
        XCTAssertEqual(next.text, "")
        XCTAssertEqual(next.previous, "доброго")
        XCTAssertEqual(next.replacement("ранку"), "ранку ")
        XCTAssertNil(KeyboardWord(before: "Доброго. ", after: "", selection: nil))
        XCTAssertNil(KeyboardWord(before: "Доброго\n", after: "", selection: nil))
        let middle = try XCTUnwrap(KeyboardWord(before: "дякую ва", after: "м!", selection: nil))
        XCTAssertEqual(middle.previous, "дякую")
        XCTAssertEqual(middle.text, "вам")
        XCTAssertEqual(middle.replacement("вам"), "вам")
    }

    func testCustomDictionaryKeepsLanguagesSeparateAndRejectsInvalidEntries() throws {
        var settings = KeyboardDictionarySettings()
        try settings.add(.init(layout: .ukrainian, input: "тс", output: "Тестове скорочення"))
        try settings.add(.init(layout: .english, input: "тс", output: "Another output"))
        XCTAssertEqual(settings.entries.count, 2)
        try settings.add(.init(layout: .ukrainian, input: "ТС", output: "Оновлена заміна"))
        XCTAssertEqual(settings.entries.count, 2)
        XCTAssertEqual(settings.entries.first?.output, "Оновлена заміна")
        let editedID = settings.entries[0].id
        try settings.add(.init(id: editedID, layout: .ukrainian, input: "нове", output: "Нова заміна"))
        XCTAssertEqual(settings.entries.count, 2)
        XCTAssertEqual(Set(settings.entries.map(\.id)).count, 2)
        XCTAssertFalse(settings.entries.contains { $0.layout == .ukrainian && $0.key == "тс" })
        XCTAssertThrowsError(try KeyboardDictionaryEntry(layout: .english, input: "two words", output: "one"))
        XCTAssertThrowsError(try KeyboardDictionaryEntry(layout: .english, input: "", output: "one"))
        XCTAssertThrowsError(try KeyboardDictionaryEntry(layout: .english, input: "one", output: "line\nbreak"))
        XCTAssertThrowsError(try KeyboardDictionaryEntry(layout: .english, input: "one", output: String(repeating: "a", count: 161)))
        XCTAssertEqual(try JSONDecoder().decode(KeyboardDictionarySettings.self,
                                               from: JSONEncoder().encode(settings)).validated(), settings)
        XCTAssertEqual(KeyboardDictionarySettings().generation, KeyboardDictionarySettings().generation)
    }

    func testLearningIsBoundedAndDoesNotRecordCompleteMessages() throws {
        var learned = KeyboardLearnedVocabulary(generation: UUID())
        learned.record("Привіт", after: "добрий")
        learned.record("Привіт", after: "добрий")
        XCTAssertEqual(learned.words["привіт"]?.count, 2)
        XCTAssertEqual(learned.contexts["добрий"]?["привіт"], 2)
        learned.record("a whole private message", after: nil)
        learned.record("name@example.com", after: nil)
        XCTAssertEqual(learned.words.count, 1)
        for index in 0..<400 {
            let suffix = String(UnicodeScalar(0x4e00 + index)!)
            learned.record("word" + suffix, after: "before" + suffix)
        }
        XCTAssertLessThanOrEqual(learned.words.count, KeyboardLearnedVocabulary.maximumWords)
        XCTAssertLessThanOrEqual(learned.contexts.count, KeyboardLearnedVocabulary.maximumContexts)
        let decoded = try JSONDecoder().decode(KeyboardLearnedVocabulary.self, from: JSONEncoder().encode(learned))
        XCTAssertLessThanOrEqual(decoded.validated().words.count, 256)
    }

    func testSuggestionEngineProtectsKnownWordsAndOffersContext() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        let known = try XCTUnwrap(KeyboardWord(before: "налаштування", after: "", selection: nil))
        let result = await engine.match(for: known, layout: .ukrainian)
        XCTAssertTrue(result.indexed)
        XCTAssertTrue(result.known)
        XCTAssertTrue(result.corrections.isEmpty)
        let next = try XCTUnwrap(KeyboardWord(before: "доброго ", after: "", selection: nil))
        let context = await engine.match(for: next, layout: .ukrainian)
        XCTAssertTrue(context.predictions.contains("ранку"))
        await engine.setSupplementary([.init(input: "myshortcut", output: "My personal phrase")])
        let shortcut = try XCTUnwrap(KeyboardWord(before: "myshortcut", after: "", selection: nil))
        let expanded = await engine.match(for: shortcut, layout: .english)
        XCTAssertTrue(expanded.preferred.contains("My personal phrase"))
        await engine.setSupplementary([.init(input: "Frobnicator", output: "Frobnicator")])
        let misspelled = try XCTUnwrap(KeyboardWord(before: "Frobnictor", after: "", selection: nil))
        let corrected = await engine.match(for: misspelled, layout: .english)
        XCTAssertTrue(corrected.corrections.contains("Frobnicator"))
        await engine.release()
    }

    func testInteriorTyposRemainVisibleAtEveryCaretPositionWithFollowingText() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, typo, expected) in [(KeyboardLayout.english, "helo", "hello"),
                                          (.english, "keybpard", "keyboard"),
                                          (.english, "workd", "world"),
                                          (.ukrainian, "клпвіатура", "клавіатура")] {
            await engine.prepare(layout)
            for position in 0...typo.count {
                let word = try XCTUnwrap(KeyboardWord(before: "👋 " + typo.prefix(position),
                                                     after: typo.dropFirst(position) + ", other words!", selection: nil))
                XCTAssertEqual(word.text, typo)
                let match = await engine.match(for: word, layout: layout)
                XCTAssertTrue(match.choices(for: word).contains(expected), "\(typo), caret \(position)")
                XCTAssertEqual(word.replacement(expected), expected)
            }
            let selected = try XCTUnwrap(KeyboardWord(before: "👋 ", after: ", other words!", selection: typo))
            let match = await engine.match(for: selected, layout: layout)
            XCTAssertTrue(match.choices(for: selected).contains(expected))
        }
    }

    func testSuggestionOrderingDistinguishesRevisingFromContinuingToType() throws {
        let match = KeyboardCompletionLexicon.Match(known: false, completions: ["heloise", "helots"],
                                                     corrections: ["hello", "help"])
        let typing = try XCTUnwrap(KeyboardWord(before: "helo", after: "", selection: nil))
        XCTAssertEqual(match.choices(for: typing), ["helo", "heloise", "helots"])
        for after in [" next words", ", next words!", "\nnext line"] {
            let revising = try XCTUnwrap(KeyboardWord(before: "helo", after: after, selection: nil))
            XCTAssertEqual(match.choices(for: revising), ["helo", "hello", "help"])
        }
        let middle = try XCTUnwrap(KeyboardWord(before: "he", after: "lo", selection: nil))
        XCTAssertEqual(match.choices(for: middle), ["helo", "hello", "help"])
        XCTAssertEqual(match.choices(for: middle, checkerWords: ["heloise", "helots"]), ["helo", "hello", "help"])
        let preferred = KeyboardCompletionLexicon.Match(known: false, completions: ["heloise"],
                                                         corrections: ["hello"], preferred: ["My phrase"])
        XCTAssertEqual(preferred.choices(for: middle), ["helo", "My phrase", "hello"])
        let boundary = try XCTUnwrap(KeyboardWord(before: "say ", after: "", selection: nil))
        let next = KeyboardCompletionLexicon.Match(known: false, completions: [], corrections: [],
                                                  predictions: ["hello", "hi", "hey", "goodbye"])
        XCTAssertEqual(next.choices(for: boundary), ["hello", "hi", "hey"])
    }

    func testContextCompletionKeepsThePredictedWordAfterTypingItsFirstLetter() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, previous, expected) in [
            (KeyboardLayout.english, "good", "morning"), (.english, "best", "regards"),
            (.ukrainian, "доброго", "ранку"), (.ukrainian, "будь", "ласка"),
            (.german, "guten", "morgen"), (.spanish, "buenos", "días"),
            (.french, "merci", "beaucoup"), (.italian, "grazie", "mille"),
            (.polish, "dzień", "dobry"), (.portuguese, "bom", "dia"),
            (.russian, "доброе", "утро"), (.czech, "dobrý", "den"),
            (.hindi, "बहुत", "धन्यवाद"), (.dutch, "hartelijk", "bedankt"),
            (.swedish, "god", "morgon")
        ] {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: previous + " " + expected.prefix(1), after: "", selection: nil))
            let match = await engine.match(for: word, layout: layout)
            XCTAssertEqual(firstSuggestion(match.choices(for: word), for: word), expected, layout.rawValue)
        }
        await engine.prepare(.english)
        let word = try XCTUnwrap(KeyboardWord(before: "workd", after: " next.", selection: nil))
        let corrected = await engine.match(for: word, layout: .english)
        XCTAssertEqual(corrected.corrections.first, "world")
    }

    func testSystemWordsCompeteWithContextWhileRealShortcutsKeepPriority() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.english)
        await engine.setSupplementary([.init(input: "m", output: "M"),
                                       .init(input: "Madera", output: "Madera"),
                                       .init(input: "brb", output: "Be right back")])
        let contextual = try XCTUnwrap(KeyboardWord(before: "good m", after: "", selection: nil))
        let match = await engine.match(for: contextual, layout: .english)
        XCTAssertTrue(match.preferred.isEmpty)
        XCTAssertEqual(match.completions.first, "morning")
        let proper = try XCTUnwrap(KeyboardWord(before: "mad", after: "", selection: nil))
        let name = await engine.match(for: proper, layout: .english)
        XCTAssertTrue(name.completions.contains("Madera"))
        let shortcut = try XCTUnwrap(KeyboardWord(before: "brb", after: "", selection: nil))
        let replacement = await engine.match(for: shortcut, layout: .english)
        XCTAssertEqual(replacement.preferred.first, "Be right back")
    }

    func testRepeatedCandidatesDoNotHideDistinctCompletions() throws {
        let word = try XCTUnwrap(KeyboardWord(before: "keyb", after: "", selection: nil))
        XCTAssertEqual(word.completions(Array(repeating: "keyboard", count: 12) + ["keyboards", "keyboarding"]),
                       ["keyboard", "keyboards", "keyboarding"])
        let apostrophe = try XCTUnwrap(KeyboardWord(before: "п", after: "", selection: nil))
        XCTAssertEqual(apostrophe.options(["п'ять", "п’ять", "пʼять", "привіт", "потім"]),
                       ["п'ять", "привіт", "потім"])
        XCTAssertEqual(word.options(["iPhone", "iphone"]), ["iPhone"])
    }

    func testTypoProximityUsesTheActiveLanguageAndDoesNotGuessForHindi() {
        let english = KeyboardTypoModel(layout: .english)
        XCTAssertGreaterThan(english.bonus(for: "workd", candidate: "world"), 0)
        XCTAssertEqual(english.bonus(for: "workd", candidate: "work"), 0)
        XCTAssertEqual(english.bonus(for: "z", candidate: "t"), 0)
        XCTAssertGreaterThan(KeyboardTypoModel(layout: .german).bonus(for: "z", candidate: "t"), 0)
        XCTAssertGreaterThan(KeyboardTypoModel(layout: .ukrainian).bonus(for: "і", candidate: "ф"), 0)
        XCTAssertEqual(KeyboardTypoModel(layout: .hindi).bonus(for: "न", candidate: "म"), 0)
    }

    func testSharedDictionaryPersistsExpandsAndClearsOnlyLearning() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Dictionary mutation fixtures run only in the isolated simulator.")
        #else
        let original: KeyboardDictionarySettings
        do {
            original = try DictationBridge.keyboardDictionarySettings()
        } catch DictationBridge.BridgeError.missingGroup {
            throw XCTSkip("An unsigned build has no shared access group.")
        }
        let saved = try DictationBridge.keyboardLearning(.english, generation: original.generation)
        defer {
            try? DictationBridge.setKeyboardDictionarySettings(original)
            try? DictationBridge.setKeyboardLearning(saved, layout: .english)
        }
        var settings = original
        settings.learningEnabled = true
        settings.generation = UUID()
        try settings.add(.init(layout: .english, input: "tacetqax", output: "Tacet QA phrase"))
        try DictationBridge.setKeyboardDictionarySettings(settings)
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.english)
        let word = try XCTUnwrap(KeyboardWord(before: "tacetqax", after: "", selection: nil))
        let result = await engine.match(for: word, layout: .english)
        XCTAssertEqual(result.preferred.first, "Tacet QA phrase")
        await engine.recordChoice("Tacetword", after: "my", layout: .english)
        await engine.recordChoice("Tacetword", after: "my", layout: .english)
        let learned = try DictationBridge.keyboardLearning(.english, generation: settings.generation)
        XCTAssertEqual(learned.words["tacetword"]?.count, 2)
        // A word corrected by hand that no dictionary knows is learned at once; a dictionary word is not.
        // Слово, виправлене власноруч, якого немає в словниках, вивчається одразу; словникове — ні.
        await engine.learnTyped("Tacetqzword", after: "my", layout: .english)
        await engine.learnTyped("house", after: "my", layout: .english)
        let typed = try DictationBridge.keyboardLearning(.english, generation: settings.generation)
        XCTAssertEqual(typed.words["tacetqzword"]?.count, 2)
        XCTAssertNil(typed.words["house"])
        let again = try XCTUnwrap(KeyboardWord(before: "Tacetqzword", after: "", selection: nil))
        let knownNow = await engine.match(for: again, layout: .english)
        XCTAssertTrue(knownNow.known)
        var crowded = learned
        for number in 0..<26 {
            let key = "learned" + String(UnicodeScalar(97 + number)!)
            crowded.words[key] = .init(display: key, count: number < 4 ? 3 : 9)
            if number < 4 { crowded.contexts["please", default: [:]][key] = 10 }
        }
        try DictationBridge.setKeyboardLearning(crowded, layout: .english)
        await engine.prepare(.english)
        let contextual = try XCTUnwrap(KeyboardWord(before: "please learned", after: "", selection: nil))
        let ranked = await engine.match(for: contextual, layout: .english)
        XCTAssertTrue(ranked.completions.prefix(3).allSatisfy { ["learneda", "learnedb", "learnedc", "learnedd"].contains($0) })
        XCTAssertFalse(ranked.completions.isEmpty)
        let reset = try DictationBridge.clearKeyboardLearning()
        XCTAssertNotEqual(reset.generation, settings.generation)
        XCTAssertTrue(reset.entries.contains { $0.input == "tacetqax" })
        XCTAssertTrue(try DictationBridge.keyboardLearning(.english, generation: reset.generation).words.isEmpty)
        await engine.release()
        #endif
    }

    func testMergedWordsAreOfferedAsTwoWordsAtEveryCaretPosition() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        for (before, after, expected) in [("Може ти пропустив і можливонам", "", "можливо нам"),
                                          ("Може ти пропустив і можливо", "нам таке", "можливо нам"),
                                          ("Може ти пропустив і моженам", " таке треба", "може нам"),
                                          ("Можливонам", "", "Можливо нам"),
                                          ("МОЖЛИВОНАМ", "", "МОЖЛИВО НАМ")] {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: nil))
            let match = await engine.match(for: word, layout: .ukrainian)
            XCTAssertEqual(match.split, expected, before + "|" + after)
            XCTAssertEqual(firstSuggestion(match.choices(for: word), for: word), expected, before + "|" + after)
        }
        // Known words and unfinished prefixes of longer words are never split.
        // Відомі слова й незавершені початки довших слів не розділяємо.
        for text in ["налаштування", "можлив", "нам"] {
            let word = try XCTUnwrap(KeyboardWord(before: text, after: "", selection: nil))
            let match = await engine.match(for: word, layout: .ukrainian)
            XCTAssertNil(match.split, text)
        }
        await engine.prepare(.english)
        let english = try XCTUnwrap(KeyboardWord(before: "I thinkthat", after: "", selection: nil))
        let joined = await engine.match(for: english, layout: .english)
        XCTAssertEqual(joined.split, "think that")
        XCTAssertEqual(joined.splitPosition, 0)
        await engine.prepare(.german)
        let compound = try XCTUnwrap(KeyboardWord(before: "Das Hausdach", after: "", selection: nil))
        let german = await engine.match(for: compound, layout: .german)
        XCTAssertTrue(german.split == nil || german.splitPosition == Int.max)
        await engine.release()
    }

    func testAgreementPrefersTheFormThatFitsThePreviousWord() throws {
        let ukrainian = try XCTUnwrap(KeyboardAgreementModel.bundled(for: .ukrainian))
        XCTAssertGreaterThan(ukrainian.boost(after: "ти", candidate: "знаєш"), ukrainian.boost(after: "ти", candidate: "знаю"))
        XCTAssertGreaterThan(ukrainian.boost(after: "в", candidate: "україні"), ukrainian.boost(after: "в", candidate: "україна"))
        XCTAssertGreaterThan(ukrainian.boost(after: "моєї", candidate: "мами"), ukrainian.boost(after: "моєї", candidate: "мама"))
        XCTAssertEqual(ukrainian.boost(after: nil, candidate: "знаєш"), 0)
        XCTAssertLessThanOrEqual(abs(ukrainian.boost(after: "до", candidate: "магазину")), KeyboardAgreementModel.maximumBoost)
        let russian = try XCTUnwrap(KeyboardAgreementModel.bundled(for: .russian))
        XCTAssertGreaterThan(russian.boost(after: "я", candidate: "хочу"), russian.boost(after: "я", candidate: "хочет"))
        // Held-out evaluation showed no gain for Dutch, so its model ships disabled.
        // Для нідерландської перевірка не показала виграшу, тому модель вимкнена.
        XCTAssertNil(KeyboardAgreementModel.bundled(for: .dutch))
    }

    func testRevisitingAKnownWordOffersFormsThatAgreeWithContext() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        for (before, after, expected) in [("Я піду до магазин", " завтра", "магазину"),
                                          ("ти знаю", " це", "знаєш"),
                                          ("Ми живемо в україна", " давно", "україні")] {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: nil))
            let match = await engine.match(for: word, layout: .ukrainian)
            XCTAssertTrue(match.known, before)
            XCTAssertTrue(match.forms.contains(expected), "\(before): \(match.forms)")
            XCTAssertTrue(match.choices(for: word).contains(expected), "\(before): \(match.choices(for: word))")
        }
        // While a word is still being typed at the end, other forms do not interrupt.
        // Поки слово набирається в кінці, інші форми не втручаються.
        let typing = try XCTUnwrap(KeyboardWord(before: "ти знаю", after: "", selection: nil))
        let typed = await engine.match(for: typing, layout: .ukrainian)
        XCTAssertTrue(typed.forms.isEmpty)
        await engine.release()
    }

    func testSplitHandlesCaseBoundariesTrailingLettersAndCompetingCompletions() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        // A capital or a change of script inside a word marks the missed space; spelling is kept.
        // Велика літера чи зміна письма всередині слова позначають пропущений пробіл.
        for (text, expected) in [("Він грає для Nintendo", "для Nintendo"), ("між пунктамиНародичі", "пунктами Народичі")] {
            let typed = text.replacingOccurrences(of: expected, with: expected.replacingOccurrences(of: " ", with: ""))
            let word = try XCTUnwrap(KeyboardWord(before: typed, after: "", selection: nil))
            let match = await engine.match(for: word, layout: .ukrainian)
            XCTAssertEqual(match.split, expected, typed)
            XCTAssertEqual(firstSuggestion(match.choices(for: word), for: word), expected, typed)
        }
        // Weaker common halves still split (між + населеними).
        let common = try XCTUnwrap(KeyboardWord(before: "дорога міжнаселеними", after: "", selection: nil))
        let joined = await engine.match(for: common, layout: .ukrainian)
        XCTAssertEqual(joined.split, "між населеними")
        await engine.prepare(.russian)
        // A trailing single letter is a doubled key, not a word.
        // Одна літера в кінці — подвоєне натискання, а не слово.
        let doubled = try XCTUnwrap(KeyboardWord(before: "для удобного и безопасноо", after: "", selection: nil))
        let fixed = await engine.match(for: doubled, layout: .russian)
        XCTAssertNil(fixed.split)
        XCTAssertTrue(fixed.choices(for: doubled).contains("безопасно"), "\(fixed.choices(for: doubled))")
        await engine.prepare(.english)
        // A clear pair competes with the leading completion for the second slot.
        // Явна пара змагається з першим доповненням за друге місце.
        let overin = try XCTUnwrap(KeyboardWord(before: "they are sitting overin", after: "", selection: nil))
        let shown = await engine.match(for: overin, layout: .english)
        XCTAssertTrue(shown.choices(for: overin).prefix(3).contains("over in"), "\(shown.choices(for: overin))")
        await engine.release()
    }

    func testABarePrefixShowsThreeCompletionsAndNoShorterFix() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        for before in ["Це загальна заг", "Місто Зап"] {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: "", selection: nil))
            let choices = await engine.match(for: word, layout: .ukrainian).choices(for: word)
            XCTAssertEqual(choices.count, 3, before)
            XCTAssertFalse(choices.contains(word.text), "\(before): \(choices)")
            XCTAssertFalse(choices.map(KeyboardWord.completionKey).contains("за"), "\(before): \(choices)")
            XCTAssertTrue(choices.allSatisfy { KeyboardWord.completionKey($0).hasPrefix(KeyboardWord.completionKey(word.text)) },
                          "\(before): \(choices)")
        }
        // A typed word that already is a word stays on the bar so it can be kept as typed.
        // Набране, що вже є словом, лишається на панелі, щоб його можна було залишити.
        let known = try XCTUnwrap(KeyboardWord(before: "Я при", after: "", selection: nil))
        let choices = await engine.match(for: known, layout: .ukrainian).choices(for: known)
        XCTAssertEqual(choices.first, "при")
        await engine.release()
    }
}
