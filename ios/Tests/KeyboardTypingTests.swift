import XCTest
@testable import Tacet

final class KeyboardTypingTests: XCTestCase {
    func testDoubleSpaceShortcutEndsWordsAcrossLanguagesAndNumbers() {
        for word in ["Hello", "Привіт", "Привет", "cafe\u{301}", "你好", "2026", "«Привіт»"] {
            var shortcut = KeyboardSpaceShortcut()
            let document = UUID()
            XCTAssertFalse(shortcut.replacesSpace(before: word, after: " tomorrow", selection: nil, document: document, now: 1))
            XCTAssertTrue(shortcut.replacesSpace(before: word + " ", after: " tomorrow", selection: nil, document: document, now: 1.2), word)
            XCTAssertFalse(shortcut.replacesSpace(before: word + ". ", after: " tomorrow", selection: nil, document: document, now: 1.3))
        }
    }

    func testDoubleSpaceShortcutPreservesIndentationAndPunctuation() {
        for before in [nil, "", " ", "\n", "\t", "Hello.", "Really?", "Hi!", "word,", "word  "] as [String?] {
            var shortcut = KeyboardSpaceShortcut()
            XCTAssertFalse(shortcut.replacesSpace(before: before, after: nil, selection: nil, document: nil, now: 1))
            XCTAssertFalse(shortcut.replacesSpace(before: before.map { $0 + " " }, after: nil, selection: nil, document: nil, now: 1.1))
        }
    }

    func testDoubleSpaceShortcutRejectsStaleChangedOrSelectedContext() {
        let document = UUID()
        for scenario in 0..<6 {
            var shortcut = KeyboardSpaceShortcut()
            XCTAssertFalse(shortcut.replacesSpace(before: "Hello", after: "next", selection: nil, document: document, now: 1))
            XCTAssertFalse(shortcut.replacesSpace(before: scenario == 0 ? "Other " : "Hello ",
                after: scenario == 1 ? "changed" : "next", selection: scenario == 2 ? "selected" : nil,
                document: scenario == 3 ? UUID() : document, now: scenario == 4 ? 2 : scenario == 5 ? 0.9 : 1.1))
        }
        var shortcut = KeyboardSpaceShortcut()
        XCTAssertFalse(shortcut.replacesSpace(before: "Hello", after: nil, selection: "selected", document: document, now: 1))
        XCTAssertFalse(shortcut.replacesSpace(before: "Hello ", after: nil, selection: nil, document: document, now: 1.1))
    }

    func testDoubleSpaceShortcutBoundsContextAndResetsOnOtherEdits() {
        var shortcut = KeyboardSpaceShortcut()
        let text = String(repeating: "слово ", count: 100) + "Привіт"
        XCTAssertFalse(shortcut.replacesSpace(before: text, after: nil, selection: nil, document: nil, now: 1))
        XCTAssertTrue(shortcut.replacesSpace(before: text + " ", after: nil, selection: nil, document: nil, now: 1.1))
        XCTAssertFalse(shortcut.replacesSpace(before: "Hello", after: nil, selection: nil, document: nil, now: 2))
        shortcut.reset()
        XCTAssertFalse(shortcut.replacesSpace(before: "Hello ", after: nil, selection: nil, document: nil, now: 2.1))
    }

    func testPhraseHistoryIsBoundedAndStopsAtSentenceBoundaries() throws {
        XCTAssertEqual(KeyboardWord.precedingWords(in: "Я Пойду на "), ["пойду", "на"])
        XCTAssertEqual(KeyboardWord.precedingWords(in: "пойду. На "), ["на"])
        XCTAssertEqual(KeyboardWord.precedingWords(in: "пойду\nна "), ["на"])
        XCTAssertEqual(KeyboardWord.precedingWords(in: "пойду, на "), ["на"])
        XCTAssertEqual(KeyboardWord.precedingWords(in: "пойду  \tна "), ["пойду", "на"])
        XCTAssertTrue(KeyboardWord.precedingWords(in: String(repeating: "x", count: 49) + " ").isEmpty)
        let middle = try XCTUnwrap(KeyboardWord(before: "Пойду на про", after: "гу", selection: nil))
        XCTAssertEqual(middle.contextWords, ["пойду", "на"])
        XCTAssertEqual(middle.previous, "на")
        let selected = try XCTUnwrap(KeyboardWord(before: "Пойду на ", after: "", selection: "прогу"))
        XCTAssertEqual(selected.contextWords, middle.contextWords)
        XCTAssertEqual(selected.previous, "на")
    }

    func testSentenceCapitalizationFollowsContext() {
        let mode = KeyboardCapitalization.sentences
        XCTAssertTrue(mode.startsUppercase(after: ""))
        XCTAssertTrue(mode.startsUppercase(after: "Привіт. "))
        XCTAssertTrue(mode.startsUppercase(after: "Він сказав: «Привіт!» "))
        XCTAssertTrue(mode.startsUppercase(after: "Новий абзац\n"))
        XCTAssertTrue(mode.startsUppercase(after: "Here we go. \""))
        XCTAssertFalse(mode.startsUppercase(after: "Привіт"))
        XCTAssertFalse(mode.startsUppercase(after: "Привіт, "))
        XCTAssertFalse(mode.startsUppercase(after: "https://example."))
    }

    func testCapitalizationModesRespectTheHostField() {
        XCTAssertFalse(KeyboardCapitalization.none.startsUppercase(after: ""))
        XCTAssertTrue(KeyboardCapitalization.words.startsUppercase(after: "one "))
        XCTAssertFalse(KeyboardCapitalization.words.startsUppercase(after: "one"))
        XCTAssertTrue(KeyboardCapitalization.allCharacters.startsUppercase(after: "ABC"))
    }

    func testWordReplacementPreservesSeparatorsAndUsesGraphemes() throws {
        let current = try XCTUnwrap(KeyboardWord(before: "добрий, ‘п’яти", after: "", selection: nil))
        XCTAssertEqual(current.text, "п’яти")
        XCTAssertEqual(current.replacement("п’ятиденний"), "п’ятиденний ")

        let beforePunctuation = try XCTUnwrap(KeyboardWord(before: "say helo", after: "!", selection: ""))
        XCTAssertEqual(beforePunctuation.replacement("hello"), "hello")
        let accent = try XCTUnwrap(KeyboardWord(before: "the cafe\u{301}", after: nil, selection: nil))
        XCTAssertEqual(accent.text.count, 4)
    }

    func testSuggestionsIgnoreBlankContextAndPartialSelections() {
        XCTAssertNil(KeyboardWord(before: "", after: nil, selection: nil))
        XCTAssertNil(KeyboardWord(before: "   ", after: nil, selection: nil))
        XCTAssertEqual(KeyboardWord(before: "some ", after: nil, selection: nil)?.previous, "some")
        XCTAssertEqual(KeyboardWord(before: "some ", after: nil, selection: nil)?.text, "")
        XCTAssertNil(KeyboardWord(before: "old", after: "", selection: "text"))
        XCTAssertNil(KeyboardWord(before: "", after: "", selection: "two words"))
        XCTAssertNil(KeyboardWord(before: String(repeating: "a", count: 49), after: "", selection: nil))
    }

    func testSuggestionsUseWholeWordAtCursorAndPreserveSpacesAroundSelection() throws {
        let midword = try XCTUnwrap(KeyboardWord(before: "fix te", after: "h now", selection: nil))
        XCTAssertEqual(midword.text, "teh")
        XCTAssertEqual(midword.trailing, "h")
        XCTAssertEqual(midword.replacement("the"), "the")

        let beforeWord = try XCTUnwrap(KeyboardWord(before: "fix ", after: "teh now", selection: nil))
        XCTAssertEqual(beforeWord.trailing, "teh")
        XCTAssertEqual(beforeWord.text, midword.text)

        let selection = try XCTUnwrap(KeyboardWord(before: "fix ", after: ", now", selection: "teh"))
        XCTAssertTrue(selection.selected)
        XCTAssertEqual(selection.replacement("the"), "the")
    }

    func testHeldDeletionAcceleratesAndLimitsEachBatch() {
        XCTAssertEqual(KeyboardDeletion.unit(after: .seconds(KeyboardDeletion.holdSeconds)), .character)
        XCTAssertEqual(KeyboardDeletion.unit(after: .milliseconds(799)), .character)
        XCTAssertEqual(KeyboardDeletion.unit(after: .milliseconds(800)), .word)
        XCTAssertEqual(KeyboardDeletion.unit(after: .seconds(2)), .word)
        XCTAssertLessThan(KeyboardDeletion.interval(for: .character), .milliseconds(84))
        XCTAssertEqual(KeyboardDeletion.unit(after: .seconds(4)), .sentence)
        XCTAssertEqual(KeyboardDeletion.unit(after: .seconds(6)), .paragraph)
        XCTAssertEqual(KeyboardDeletion.count(in: "a👨‍👩‍👧‍👦", unit: .character), 1)
        XCTAssertEqual(KeyboardDeletion.count(in: "one two ", unit: .word), 4)
        XCTAssertEqual(KeyboardDeletion.count(in: "вже п'ять", unit: .word), 5)
        XCTAssertEqual(KeyboardDeletion.count(in: "One. Two here.", unit: .sentence), 10)
        XCTAssertEqual(KeyboardDeletion.count(in: "One.\nTwo here. Last.", unit: .paragraph), 15)
        XCTAssertEqual(KeyboardDeletion.count(in: String(repeating: "x", count: 500), unit: .paragraph), 64)
    }

    func testTrackpadClampsAndKeepsTheColumnWhenAMatchingLineExists() {
        XCTAssertEqual(KeyboardCursor.horizontalOffset(before: "a👩🏽‍💻", after: "z", steps: -5), -8)
        XCTAssertEqual(KeyboardCursor.horizontalOffset(before: "abc", after: "z", steps: 5), 1)
        XCTAssertEqual(KeyboardCursor.verticalOffset(before: "first\nab", after: "cd\nxyz", down: false), -6)
        XCTAssertEqual(KeyboardCursor.verticalOffset(before: "first\nab", after: "cd\nxyz", down: true), 5)
        XCTAssertEqual(KeyboardCursor.verticalOffset(before: "ab", after: "cd", down: true), 0)
    }

    func testTrackpadOffsetsRespectComposedCharactersAndLineBreaks() {
        XCTAssertEqual(KeyboardCursor.horizontalOffset(before: "", after: "👩🏽‍💻z", steps: 1), 7)
        XCTAssertEqual(KeyboardCursor.verticalOffset(before: "🔵abcd\r\n🤝ab", after: "", down: false), -8)
        XCTAssertEqual(KeyboardCursor.verticalOffset(before: "a", after: "b\r\n🤝cd", down: true), 5)
        XCTAssertEqual(KeyboardCursor.offset(toColumn: 1, before: "aa\n🔵🤝", after: ""), -2)
        XCTAssertEqual(KeyboardCursor.offset(toColumn: 2, before: "a", after: "🤝\nc"), 2)
    }

    func testCandidatesAreDistinctAndDictionaryMatchesOnlySelectedLanguage() throws {
        let word = try XCTUnwrap(KeyboardWord(before: "teh", after: nil, selection: nil))
        XCTAssertEqual(word.options(["teh", "", "the", "THE", "ten", "tech", "other"]), ["the", "ten", "tech"])
        let languages = ["en_GB", "en_US", "uk", "pt_BR", "ru_RU"]
        XCTAssertEqual(KeyboardWord.dictionary(for: .english, in: languages), "en_US")
        XCTAssertEqual(KeyboardWord.dictionary(for: .ukrainian, in: languages), "uk")
        XCTAssertEqual(KeyboardWord.dictionary(for: .portuguese, in: languages), "pt_BR")
        XCTAssertEqual(KeyboardWord.dictionary(for: .russian, in: languages), "ru_RU")
        XCTAssertNil(KeyboardWord.dictionary(for: .spanish, in: languages))
    }

    func testRequestedLayoutsAreAvailableAndCzechSupportsAccents() {
        let requested: Set<KeyboardLayout> = [.czech, .spanish, .portuguese, .german, .french, .italian]
        XCTAssertTrue(requested.isSubset(of: KeyboardLayout.allCases))
        XCTAssertTrue(requested.isSubset(of: KeyboardLayout.defaults))
        XCTAssertEqual(KeyboardLayout.ordered([.english, .czech]), [.english, .czech])
        XCTAssertEqual(KeyboardLayout.czech.speechLocale, "cs-CZ")
        XCTAssertTrue(KeyboardLayout.czech.letters[0].hasPrefix("qwertz"))
        XCTAssertEqual(KeyboardLayout.czech.alternatives(for: "e"), "ěé")
        XCTAssertEqual(KeyboardLayout.czech.alternatives(for: "u"), "ůú")
        XCTAssertEqual(KeyboardWord.dictionary(for: .czech, in: ["sk", "cs_CZ"]), "cs_CZ")
    }

    func testDutchAndSwedishTypingKeysAndLocales() {
        XCTAssertEqual(KeyboardLayout.dutch.speechLocale, "nl-NL")
        XCTAssertEqual(KeyboardLayout.dutch.code, "NL")
        XCTAssertEqual(KeyboardLayout.dutch.letters.first, "qwertyuiop")
        XCTAssertTrue(KeyboardLayout.dutch.alternatives(for: "e").contains("ë"))
        XCTAssertEqual(KeyboardLayout.swedish.speechLocale, "sv-SE")
        XCTAssertEqual(KeyboardLayout.swedish.code, "SV")
        XCTAssertEqual(KeyboardLayout.swedish.letters, ["qwertyuiopå", "asdfghjklöä", "zxcvbnm"])
    }

    func testChineseAndHindiProvideExplicitOptionalLayouts() throws {
        XCTAssertEqual(KeyboardLayout.chinesePinyin.id, "zh")
        XCTAssertEqual(KeyboardLayout.chinesePinyin.speechLocale, "zh-CN")
        XCTAssertTrue(KeyboardLayout.chinesePinyin.usesPinyin)
        XCTAssertFalse(KeyboardLayout.chinesePinyin.supportsAutomaticCapitalization)
        XCTAssertEqual(KeyboardLayout.hindi.id, "hi")
        XCTAssertEqual(KeyboardLayout.hindi.speechLocale, "hi-IN")
        XCTAssertFalse(KeyboardLayout.hindi.supportsAutomaticCapitalization)
        XCTAssertEqual(KeyboardLayout.ordered([.hindi, .english, .chinesePinyin]), [.english, .chinesePinyin, .hindi])
        XCTAssertFalse(KeyboardLayout.defaults.contains(.chinesePinyin))
        XCTAssertFalse(KeyboardLayout.defaults.contains(.hindi))

        let keys = KeyboardLayout.hindi.keys.flatMap { $0 }
        let vowel = try XCTUnwrap(keys.first { $0.text == "ा" })
        let consonant = try XCTUnwrap(keys.first { $0.text == "क" })
        let halant = try XCTUnwrap(keys.first { $0.text == "्" })
        XCTAssertEqual(vowel.output(shift: true), "आ")
        XCTAssertEqual(halant.output(shift: true), "अ")
        XCTAssertEqual(KeyboardLayout.Key.title(for: vowel.text), "◌ा")
        XCTAssertEqual(consonant.text + vowel.text, "का")
        XCTAssertEqual(consonant.text + halant.text + "ष", "क्ष")
    }

    func testPinyinCompositionIsBoundedAndRemovesOnlyItsLastLetter() {
        var draft = KeyboardPinyinComposition()
        for key in ["N", "i", "3", "哈", "h", "a", "o"] { draft.append(key) }
        XCTAssertEqual(draft.text, "nihao")
        draft.deleteBackward()
        XCTAssertEqual(draft.text, "niha")
        for _ in 0..<100 { draft.append("a") }
        XCTAssertEqual(draft.text.count, KeyboardPinyinComposition.maximumLength)
    }

    func testPinyinDictionaryPreservesAuthenticRankAndIgnoresInvalidRows() {
        let dictionary = KeyboardPinyinDictionary(contents: "ni\t你\nni\t尼\nni\t你\nnihao\t你好\nnv\t女\nN\t嗯\ninvalid\n")
        XCTAssertEqual(dictionary.candidates(for: "ni"), ["你", "尼"])
        XCTAssertEqual(dictionary.candidates(for: "nihao"), ["你好"])
        XCTAssertEqual(dictionary.candidates(for: "nv"), ["女"])
        XCTAssertTrue(dictionary.candidates(for: "N").isEmpty)
        XCTAssertTrue(dictionary.candidates(for: "missing").isEmpty)
    }

    func testSpellingCorrectionsKeepNearbyTyposAndRejectUnrelatedWords() throws {
        let word = try XCTUnwrap(KeyboardWord(before: "teh", after: nil, selection: nil))
        XCTAssertEqual(word.corrections(["the", "THE", "ten", "technology", "today", "ten hours"]),
                       ["the", "ten"])
        let ukrainian = try XCTUnwrap(KeyboardWord(before: "првиіт", after: nil, selection: nil))
        XCTAssertEqual(ukrainian.corrections(["привіт", "вітаю", "добридень"]), ["привіт"])
    }

    func testALongWordReducesTheStripToTwoWiderSuggestions() {
        let tenPerLetter: (Int, String) -> CGFloat = { _, title in CGFloat(title.count) * 10 }
        // Everything fits one of three slots: all three stay.
        XCTAssertEqual(KeyboardStripFit.choices(["так", "та", "там"], slotWidth: 100, width: tenPerLetter),
                       ["так", "та", "там"])
        // The third word is too long for a slot: the literal and the best suggestion stay.
        XCTAssertEqual(KeyboardStripFit.choices(["доброго", "добрий", "довгождане"], slotWidth: 90, width: tenPerLetter),
                       ["доброго", "добрий"])
        // A long literal is what makes the strip narrow, whichever suggestions follow it.
        XCTAssertEqual(KeyboardStripFit.choices(["співробітни", "співробітник", "співробітниця"], slotWidth: 100,
                                                width: tenPerLetter), ["співробітни", "співробітник"])
        // The quotes around the typed word count towards the first slot.
        let quoted: (Int, String) -> CGFloat = { index, title in CGFloat(title.count + (index == 0 ? 2 : 0)) * 10 }
        XCTAssertEqual(KeyboardStripFit.choices(["доброго", "добре", "добро"], slotWidth: 80, width: quoted),
                       ["доброго", "добре"])
        XCTAssertEqual(KeyboardStripFit.choices(["добро", "добре", "добра"], slotWidth: 80, width: quoted),
                       ["добро", "добре", "добра"])
        // Two choices or an unknown width are never trimmed.
        XCTAssertEqual(KeyboardStripFit.choices(["a", "довгождане"], slotWidth: 10, width: tenPerLetter), ["a", "довгождане"])
        XCTAssertEqual(KeyboardStripFit.choices(["a", "b", "довгождане"], slotWidth: 0, width: tenPerLetter),
                       ["a", "b", "довгождане"])
    }

    func testAWordWithTwoMistakesIsCorrectedFromFourLetters() throws {
        let vocabulary = ["привіт", "привід", "слово"].map { Array($0) }
        // «приваг» differs from «привіт» in two letters (owner, 2026-12-10: such words must be fixed).
        let two = try XCTUnwrap(KeyboardWord(before: "приваг", after: "", selection: nil))
        XCTAssertEqual(two.corrections(["привіт"]), ["привіт"])
        XCTAssertEqual(two.correctionDistance(to: "привіт"), 2)
        XCTAssertEqual(two.nearby(in: vocabulary).first, "привіт")
        // Four typed letters are enough for two changes («сліо» → «слово»: one letter replaced, one added) …
        let four = try XCTUnwrap(KeyboardWord(before: "сліо", after: "", selection: nil))
        XCTAssertEqual(four.correctionDistance(to: "слово"), 2)
        XCTAssertEqual(four.nearby(in: vocabulary), ["слово"])
        // … a word of three letters is still fixed one change at a time, never two.
        let three = try XCTUnwrap(KeyboardWord(before: "сіо", after: "", selection: nil))
        XCTAssertNil(three.correctionDistance(to: "слово"))
        XCTAssertTrue(three.nearby(in: vocabulary).isEmpty)
        // A swapped neighbouring pair is still a single mistake.
        let swapped = try XCTUnwrap(KeyboardWord(before: "првиіт", after: "", selection: nil))
        XCTAssertEqual(swapped.correctionDistance(to: "привіт"), 1)
    }

    func testVocabularyCorrectionsFindTheNearestWordsInTheTypedCase() throws {
        let vocabulary = ["привіт", "привід", "приватний", "вітаю", "пора"].map { Array($0) }
        let doubled = try XCTUnwrap(KeyboardWord(before: "Приввіт", after: "", selection: nil))
        XCTAssertEqual(doubled.nearby(in: vocabulary), ["Привіт", "Привід"])
        let middle = try XCTUnwrap(KeyboardWord(before: "прив", after: "віт", selection: nil))
        XCTAssertEqual(middle.nearby(in: vocabulary).first, "привіт")
        let exact = try XCTUnwrap(KeyboardWord(before: "привіт", after: "", selection: nil))
        XCTAssertEqual(exact.nearby(in: vocabulary), ["привід"])
        let short = try XCTUnwrap(KeyboardWord(before: "по", after: "", selection: nil))
        XCTAssertTrue(short.nearby(in: vocabulary).isEmpty)
    }

    func testCompletionsPreserveTheTypedPrefixAndVocabularyOrder() throws {
        let russian = try XCTUnwrap(KeyboardWord(before: "приве", after: "", selection: nil))
        XCTAssertEqual(russian.completions(["прива", "припев", "прив", "привет", "привезти", "привет", "приве!"]),
                       ["привет", "привезти"])
        let capitalized = try XCTUnwrap(KeyboardWord(before: "Приве", after: "!", selection: nil))
        XCTAssertEqual(capitalized.completions(["привет"]), ["Привет"])
        XCTAssertEqual(capitalized.replacement("Привет"), "Привет")
    }

    func testCompletionsFollowTheWordAroundTheCaretWhereverItSits() throws {
        // The system keyboard keeps suggesting for a selected word, a caret inside a word,
        // and a finished word followed by more text.
        let selected = try XCTUnwrap(KeyboardWord(before: "", after: "", selection: "приве"))
        XCTAssertEqual(selected.completions(["привет"]), ["привет"])
        let middle = try XCTUnwrap(KeyboardWord(before: "при", after: "ве", selection: nil))
        XCTAssertEqual(middle.text, "приве")
        XCTAssertFalse(middle.canComplete)
        XCTAssertEqual(middle.completions(["привет"]), ["привет"])
        let finished = try XCTUnwrap(KeyboardWord(before: "Відключи", after: " захист", selection: nil))
        XCTAssertTrue(finished.canComplete)
        XCTAssertFalse(finished.addsSpace)
        XCTAssertEqual(finished.completions(["відключи", "відключив", "відключила", "відкрив"]),
                       ["Відключив", "Відключила"])
        let short = try XCTUnwrap(KeyboardWord(before: "пр", after: "", selection: nil))
        XCTAssertEqual(short.completions(["привет"]), ["привет"])
        let firstLetter = try XCTUnwrap(KeyboardWord(before: "П", after: "", selection: nil))
        XCTAssertEqual(firstLetter.completions(["привіт", "пора", "година"]), ["Привіт", "Пора"])
        let apostrophe = try XCTUnwrap(KeyboardWord(before: "Пʼя", after: "", selection: nil))
        XCTAssertEqual(apostrophe.completions(["п’ять"]), ["Пʼять"])
    }

    func testPreviewStaysOnScreenAtBothEdgesEvenInLandscape() {
        for bounds in [CGRect(x: 0, y: 0, width: 402, height: 298),
                       CGRect(x: 0, y: 0, width: 756, height: 229)] {
            let left = CGRect(x: 3, y: 34, width: 34, height: 55)
            let right = CGRect(x: bounds.width - 37, y: 34, width: 34, height: 55)
            XCTAssertEqual(KeyboardPreview.frame(above: left, inside: bounds).minX, 3)
            let preview = KeyboardPreview.frame(above: right, inside: bounds)
            XCTAssertEqual(preview.maxX, bounds.width - 3)
            XCTAssertGreaterThan(preview.width, right.width)
            XCTAssertGreaterThan(preview.height, right.height)
            XCTAssertTrue(bounds.contains(preview))
            let lowerRowKey = left.offsetBy(dx: 0, dy: 54)
            let raised = KeyboardPreview.frame(above: lowerRowKey, inside: bounds)
            XCTAssertEqual(raised.maxY, lowerRowKey.minY - 3)
        }
    }

    // Owner, 2026-12-30: a selection that takes a comma, an exclamation mark, a quote or a space with the
    // word must still be corrected, and the marks stay around the replacement.
    // Власник: виділення, що захопило кому, знак оклику, лапку чи пробіл, теж має виправлятися,
    // а знаки лишаються довкола заміни.
    func testSelectionWithPunctuationStillOffersTheWordInside() throws {
        let mark = try XCTUnwrap(KeyboardWord(before: "Це було ", after: " Дякую", selection: "чудвоо!"))
        XCTAssertEqual(mark.text, "чудвоо")
        XCTAssertEqual(mark.previous, "було")
        XCTAssertEqual(mark.replacement("чудово"), "чудово!")
        let quoted = try XCTUnwrap(KeyboardWord(before: "Він сказав ", after: " і пішов", selection: "«привт»"))
        XCTAssertEqual(quoted.text, "привт")
        XCTAssertEqual(quoted.replacement("привіт"), "«привіт»")
        let spaced = try XCTUnwrap(KeyboardWord(before: "Я вже", after: "додому", selection: " йдк "))
        XCTAssertEqual(spaced.text, "йдк")
        XCTAssertEqual(spaced.previous, "вже")
        XCTAssertEqual(spaced.following, "додому")
        XCTAssertEqual(spaced.replacement("йду"), " йду ")
        XCTAssertNil(KeyboardWord(before: "", after: "", selection: "!!!"))
        XCTAssertNil(KeyboardWord(before: "", after: "", selection: "5 хвилин"))
    }

    func testAWordTypedInsideASentenceIsNotRevised() throws {
        let typed = try XCTUnwrap(KeyboardWord(before: "Я поїд", after: " додому завтра", selection: nil, typing: true))
        XCTAssertFalse(typed.revising)
        XCTAssertEqual(typed.following, "додому")
        XCTAssertEqual(typed.replacement("поїду"), "поїду")
        let revisited = try XCTUnwrap(KeyboardWord(before: "Я поїд", after: " додому завтра", selection: nil))
        XCTAssertTrue(revisited.revising)
        let inside = try XCTUnwrap(KeyboardWord(before: "Я по", after: "їд додому", selection: nil, typing: true))
        XCTAssertTrue(inside.revising)
        XCTAssertNil(try XCTUnwrap(KeyboardWord(before: "Я поїд", after: ", а ти", selection: nil)).following)
    }

    func testNumberBeforeTheWordAndMistakeLimits() throws {
        XCTAssertEqual(KeyboardWord(before: "через 5 хв", after: "", selection: nil)?.previousNumber, 5)
        XCTAssertEqual(KeyboardWord(before: "Це коштує 300 гр", after: "", selection: nil)?.previousNumber, 300)
        XCTAssertNil(try XCTUnwrap(KeyboardWord(before: "о 12:30 хв", after: "", selection: nil)).previousNumber)
        XCTAssertNil(try XCTUnwrap(KeyboardWord(before: "версія 2.5 го", after: "", selection: nil)).previousNumber)
        XCTAssertNil(try XCTUnwrap(KeyboardWord(before: "через п'ять хв", after: "", selection: nil)).previousNumber)
        XCTAssertEqual(KeyboardWord.correctionTolerance(typedLength: 3), 1)
        XCTAssertEqual(KeyboardWord.correctionTolerance(typedLength: 5), 2)
        XCTAssertEqual(KeyboardWord.correctionTolerance(typedLength: 9), 3)
        let model = KeyboardTypoModel(layout: .ukrainian)
        // A neighbouring key and a doubled letter cost less than an unrelated letter.
        // Сусідня клавіша й подвоєна літера коштують менше за чужу літеру.
        XCTAssertLessThan(model.cost(typed: Array("привцт"), candidate: Array("привіт")),
                          model.cost(typed: Array("привжт"), candidate: Array("привіт")))
        XCTAssertLessThan(model.cost(typed: Array("приввіт"), candidate: Array("привіт")), 1)
        XCTAssertLessThan(model.cost(typed: Array("прогарм"), candidate: Array("програмування"), prefix: true), 1)
    }

    // Owner, 2026-12-30: the system keyboard seems to miss less. A touch near a border goes to the letter
    // the dictionary expects; a touch near the centre of a key always stays on it.
    // Власник: системна клавіатура ніби менше промахується. Дотик біля межі йде до літери, якої очікує
    // словник; дотик біля центру клавіші завжди лишається на ній.
    func testATouchNearTheBorderGoesToTheExpectedLetter() async throws {
        XCTAssertTrue(KeyboardTouchModel.prefersNeighbour(offset: 0.4, keyWeight: nil, neighbourWeight: 4_500))
        XCTAssertFalse(KeyboardTouchModel.prefersNeighbour(offset: 0.1, keyWeight: nil, neighbourWeight: 9_000))
        XCTAssertFalse(KeyboardTouchModel.prefersNeighbour(offset: 0.4, keyWeight: 4_000, neighbourWeight: 4_500))
        XCTAssertFalse(KeyboardTouchModel.prefersNeighbour(offset: 0.45, keyWeight: nil, neighbourWeight: nil))
        XCTAssertFalse(KeyboardTouchModel.prefersNeighbour(offset: 0.2, keyWeight: 3_000, neighbourWeight: 4_500))
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        // After «приві» the dictionary expects «т» (привіт), not its neighbour «и».
        // Після «приві» словник очікує «т» (привіт), а не сусідню «и».
        let weights = await engine.nextLetters(after: "приві", layout: .ukrainian)
        XCTAssertTrue(KeyboardTouchModel.prefersNeighbour(offset: 0.4, keyWeight: weights["и"], neighbourWeight: weights["т"]))
        XCTAssertFalse(KeyboardTouchModel.prefersNeighbour(offset: 0.4, keyWeight: weights["т"], neighbourWeight: weights["и"]))
        let unknown = await engine.nextLetters(after: "щщщ", layout: .ukrainian)
        XCTAssertTrue(unknown.isEmpty)
        await engine.release()
    }
}
