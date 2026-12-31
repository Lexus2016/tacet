import XCTest
@testable import Tacet

final class KeyboardMorphologyTests: XCTestCase {
    private func tags(_ model: KeyboardMorphology, _ word: String) -> Set<String> {
        Set(model.analyse(word).map { [$0.tag.pos, $0.tag.grammaticalCase, $0.tag.number, $0.tag.gender,
                                       $0.tag.person, $0.tag.tense].joined(separator: "|") })
    }

    // Hand-checked forms with an expected reading each (gold set).
    // Вручну перевірені форми з очікуваним розбором.
    func testUkrainianGoldReadings() throws {
        let model = try XCTUnwrap(KeyboardMorphology.bundled(for: .ukrainian))
        let gold: [(String, String)] = [
            ("магазину", "N|gen|sg|m||"), ("магазині", "N|loc|sg|m||"), ("магазином", "N|ins|sg|m||"),
            ("стіл", "N|nom|sg|m||"), ("стола", "N|gen|sg|m||"), ("день", "N|nom|sg|m||"), ("дня", "N|gen|sg|m||"),
            ("ніч", "N|nom|sg|f||"), ("ночі", "N|gen|sg|f||"), ("машину", "N|acc|sg|f||"), ("руці", "N|loc|sg|f||"),
            ("роботи", "N|gen|sg|f||"), ("роботою", "N|ins|sg|f||"), ("історії", "N|gen|sg|f||"), ("землі", "N|gen|sg|f||"),
            ("місті", "N|loc|sg|n||"), ("морі", "N|loc|sg|n||"), ("громадян", "N|gen|pl|||"), ("осіб", "N|gen|pl|||"),
            ("нову", "A|acc|sg|f||"), ("нового", "A|gen|sg|m||"), ("останній", "A|nom|sg|m||"), ("моєї", "A|gen|sg|f||"),
            ("знаю", "V||sg||1|pres"), ("знаєш", "V||sg||2|pres"), ("робимо", "V||pl||1|pres"), ("кажуть", "V||pl||3|pres"),
            ("пішла", "V||sg|f||past"), ("знав", "V||sg|m||past"), ("сміється", "V||sg||3|pres"),
            ("мене", "P|gen||||"), ("нього", "P|acc||||"),
        ]
        for (word, expected) in gold { XCTAssertTrue(tags(model, word).contains(expected), "\(word): \(tags(model, word))") }
    }

    func testRussianGoldReadings() throws {
        let model = try XCTUnwrap(KeyboardMorphology.bundled(for: .russian))
        let gold: [(String, String)] = [
            ("магазина", "N|gen|sg|m||"), ("столе", "N|loc|sg|m||"), ("другу", "N|dat|sg|m||"), ("другом", "N|ins|sg|m||"),
            ("дня", "N|gen|sg|m||"), ("ночи", "N|gen|sg|f||"), ("машину", "N|acc|sg|f||"), ("воды", "N|gen|sg|f||"),
            ("истории", "N|gen|sg|f||"), ("недели", "N|gen|sg|f||"), ("граждан", "N|gen|pl|||"), ("четверг", "N|acc|sg|m||"),
            ("новую", "A|acc|sg|f||"), ("нового", "A|gen|sg|m||"), ("моей", "A|gen|sg|f||"),
            ("иду", "V||sg||1|pres"), ("идешь", "V||sg||2|pres"), ("идёт", "V||sg||3|pres"), ("говоришь", "V||sg||2|pres"),
            ("пошла", "V||sg|f||past"), ("знал", "V||sg|m||past"), ("учится", "V||sg||3|pres"), ("меня", "P|gen||||"),
        ]
        for (word, expected) in gold { XCTAssertTrue(tags(model, word).contains(expected), "\(word): \(tags(model, word))") }
    }

    func testVerdictsFollowCasePersonAndAgreement() throws {
        let ukrainian = try XCTUnwrap(KeyboardMorphology.bundled(for: .ukrainian))
        let russian = try XCTUnwrap(KeyboardMorphology.bundled(for: .russian))
        let cases: [(KeyboardMorphology, String, String, Int)] = [
            (ukrainian, "до", "магазину", 1), (ukrainian, "до", "магазині", -1), (ukrainian, "без", "води", 1),
            (ukrainian, "без", "вода", -1), (ukrainian, "ти", "знаєш", 1), (ukrainian, "ти", "знаю", -1),
            (ukrainian, "вона", "пішла", 1), (ukrainian, "вона", "пішов", -1), (ukrainian, "моєї", "мами", 1),
            (ukrainian, "моєї", "мама", -1), (ukrainian, "нову", "машину", 1), (ukrainian, "про", "кота", 1),
            (ukrainian, "про", "це", 1), (ukrainian, "за", "його", 1), (ukrainian, "з", "другом", 1),
            (russian, "к", "другу", 1), (russian, "в", "москве", 1), (russian, "в", "москва", -1),
            (russian, "я", "хочу", 1), (russian, "я", "хочет", -1), (russian, "мы", "идём", 1),
            (russian, "она", "пошла", 1), (russian, "она", "пошел", -1), (russian, "моей", "мамы", 1),
            (russian, "в", "четверг", 1), (russian, "на", "землю", 1),
        ]
        for (model, previous, word, expected) in cases {
            let constraint = try XCTUnwrap(model.constraint(after: previous), previous)
            XCTAssertEqual(model.verdict(constraint, for: word), expected, "\(previous) \(word)")
        }
        // Conjunctions and standalone demonstratives impose nothing.
        // Сполучники й самостійні вказівні слова нічого не вимагають.
        XCTAssertNil(ukrainian.constraint(after: "та"))
        XCTAssertNil(ukrainian.constraint(after: "це"))
        XCTAssertNil(russian.constraint(after: "это"))
        XCTAssertNil(KeyboardMorphology.bundled(for: .english))
    }

    // Owner, 2026-12-30: words missing from the pack, three wrong letters, a slip at the start of a word
    // still being typed, a word typed inside a sentence, numerals and words that take the infinitive.
    // Власник: слова, яких бракувало в словнику, три хибні літери, помилка на початку слова, яке ще
    // набирають, набір усередині речення, числівники та слова, що вимагають інфінітива.
    func testOwnerComplaintsOfDecember30() async throws {
        let engine = KeyboardCompletionLexicon()
        // (layout, before, after, selection, typing, expected among the alternatives shown)
        let cases: [(KeyboardLayout, String, String, String?, Bool, String)] = [
            (.ukrainian, "Нам потрібен верифікато", "", nil, false, "верифікатор"),
            (.russian, "Нам нужен верификато", "", nil, false, "верификатор"),
            (.ukrainian, "Завтра буде депло", "", nil, false, "деплой"),
            (.ukrainian, "Це вже на продакш", "", nil, false, "продакшн"),
            (.ukrainian, "Я тобі ", " це повідомлення", "напесав", false, "написав"),
            (.ukrainian, "Це було ", " Дякую", "чудвоо!", false, "чудово"),
            (.ukrainian, "Це дуже цікаве повідомдлегня", "", nil, false, "повідомлення"),
            (.russian, "Это очень интересное сообщкгние", "", nil, false, "сообщение"),
            (.ukrainian, "Мені подобається прогармув", "", nil, false, "програмування"),
            (.ukrainian, "У мена", " немає часу", nil, false, "мене"),
            (.ukrainian, "Я хочу поїх", " на море влітку", nil, true, "поїхати"),
            (.ukrainian, "Зустрінемось через 5 хви", "", nil, false, "хвилин"),
            (.russian, "Мне нужно 2 час", "", nil, false, "часа"),
            (.ukrainian, "Купи п'ять ябл", "", nil, false, "яблук"),
            (.ukrainian, "Ти можеш мені подзв", "", nil, false, "подзвонити"),
            (.russian, "Ты можешь мне позв", "", nil, false, "позвонить"),
        ]
        for (layout, before, after, selection, typing, expected) in cases {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: selection, typing: typing))
            let match = await engine.match(for: word, layout: layout)
            let visible = Array(match.choices(for: word).prefix(3)).map(KeyboardWord.completionKey)
            XCTAssertTrue(visible.contains(expected), "\(before)|\(selection ?? "")|\(after): \(visible)")
        }
        await engine.release()
    }

    // Owner, 2026-12-30: «пртваюоиво» (привабливо) showed no fix. With the caret at its end it does; after
    // the space the strip used to show only next words.
    // Власник: «пртваюоиво» не отримувало виправлення. Наприкінці слова воно є; після пробілу смуга
    // показувала лише наступні слова.
    func testThreeNeighbouringSlipsAreFixedAlsoAfterTheSpace() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        for (before, after) in [("Це виглядає пртваюоиво", ""), ("Це виглядає пртваюоиво", " і сучасно")] {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: nil))
            let match = await engine.match(for: word, layout: .ukrainian)
            XCTAssertEqual(Array(match.choices(for: word).prefix(2)), ["пртваюоиво", "привабливо"])
        }
        let spaced = try XCTUnwrap(KeyboardWord(before: "Це виглядає пртваюоиво ", after: "", selection: nil))
        XCTAssertEqual(spaced.finishedText, "Це виглядає пртваюоиво")
        let match = await engine.match(for: spaced, layout: .ukrainian)
        XCTAssertEqual(match.finishedWord, "пртваюоиво")
        XCTAssertEqual(match.choices(for: spaced).first, "привабливо")
        // A known word before the space leaves the strip to the next word.
        // Відоме слово перед пробілом лишає смугу наступному слову.
        let known = try XCTUnwrap(KeyboardWord(before: "Це виглядає привабливо ", after: "", selection: nil))
        let plain = await engine.match(for: known, layout: .ukrainian)
        XCTAssertNil(plain.finishedFix)
        XCTAssertNil(try XCTUnwrap(KeyboardWord(before: "Це виглядає пртваюоиво  ", after: "", selection: nil)).finishedText)
        await engine.release()
    }

    // Owner, 2026-12-31: ї, ґ, ё and ъ are held on і, г, е and ь. A skipped hold is put right by itself.
    // Власник: ї, ґ, ё та ъ — на утриманні і, г, е та ь. Пропущене утримання виправляється саме.
    func testSkippedHoldsAreCorrected() async throws {
        let engine = KeyboardCompletionLexicon()
        for (layout, typed, expected) in [(KeyboardLayout.ukrainian, "моі", "мої"), (.ukrainian, "Украіна", "Україна"),
                                          (.ukrainian, "приіхали", "приїхали"), (.russian, "обьяснить", "объяснить")] {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: "а " + typed, after: "", selection: nil))
            let match = await engine.match(for: word, layout: layout)
            XCTAssertEqual(match.autocorrection(for: word), expected)
            XCTAssertEqual(match.choices(for: word).dropFirst().first, expected, "\(match.choices(for: word))")
        }
        await engine.prepare(.ukrainian)
        await engine.learnTyped("моі", after: nil, layout: .ukrainian)
        let again = try XCTUnwrap(KeyboardWord(before: "а моі", after: "", selection: nil))
        let still = await engine.match(for: again, layout: .ukrainian)
        XCTAssertEqual(still.autocorrection(for: again), "мої")
        for known in ["іду", "гора", "країна", "двері"] {
            let word = try XCTUnwrap(KeyboardWord(before: "а " + known, after: "", selection: nil))
            let match = await engine.match(for: word, layout: .ukrainian)
            XCTAssertNil(match.autocorrection(for: word), known)
        }
        await engine.release()
    }

    // Owner, 2026-12-30: a selected run of words typed without spaces must be offered as separate words,
    // also when there are three of them or one has a slip.
    // Власник: виділений текст без пробілів має пропонуватися окремими словами, також коли слів три
    // або в одному з них одруківка.
    func testWordsTypedWithoutSpacesAreSeparated() async throws {
        let engine = KeyboardCompletionLexicon()
        let cases: [(KeyboardLayout, String, String)] = [
            (.ukrainian, "можливонам", "можливо нам"), (.ukrainian, "дякуюзадопомогу", "дякую за допомогу"),
            (.ukrainian, "привітяксправи", "привіт як справи"), (.ukrainian, "зустрінемосьзвтра", "зустрінемось завтра"),
            (.russian, "спасибозапомощь", "спасибо за помощь"),
        ]
        for (layout, joined, expected) in cases {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: "Я ", after: " зараз", selection: joined))
            let match = await engine.match(for: word, layout: layout)
            XCTAssertTrue(match.choices(for: word).contains(expected), "\(joined): \(match.choices(for: word))")
        }
        await engine.release()
    }

    // Owner, 2026-12-30: «Пепевір» was read as «Пепе вір»; a new sentence must keep the person and number
    // of the one before it.
    // Власник: «Пепевір» читалося як «Пепе вір»; нове речення має зберігати особу й число попереднього.
    func testASlipBeatsAMissedSpaceAndANewSentenceKeepsThePerson() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        func strip(_ before: String, _ after: String = "", selection: String? = nil) async throws -> [String] {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: selection))
            let match = await engine.match(for: word, layout: .ukrainian)
            return match.choices(for: word)
        }
        let typed = try await strip("Пепевір")
        XCTAssertTrue(typed.contains("Перевір"), "\(typed)")
        let selected = try await strip("", selection: "Пепевір")
        XCTAssertEqual(selected.dropFirst().first, "Перевір")
        let spaced = try await strip("Пепевір ")
        XCTAssertEqual(spaced.first, "Перевір")
        for (before, expected) in [("Ми завтра їдемо на море. Поїд", "Поїдемо"), ("Вона прийшла додому. Сказ", "Сказала"),
                                   ("Я вчора купив новий телефон. Зроб", "Зробив"), ("Ми купили квитки, поїд", "поїдемо")] {
            let shown = try await strip(before)
            XCTAssertEqual(shown.first { $0 != before.split(separator: " ").last.map(String.init) }, expected, "\(before): \(shown)")
        }
        XCTAssertEqual(KeyboardWord(before: "Ми їдемо на море. Поїд", after: "", selection: nil)?.earlierWords,
                       ["ми", "їдемо", "на", "море"])
        XCTAssertEqual(KeyboardWord(before: "Привіт. Ми їдемо, а потім поїд", after: "", selection: nil)?.earlierWords,
                       ["ми", "їдемо"])
        await engine.release()
    }

    // Owner, 2026-12-30: replace a word by itself only when the fix is all but certain.
    // Власник: замінювати слово самостійно лише тоді, коли виправлення майже напевно правильне.
    func testOnlyASureFixReplacesTheWordByItself() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        func automatic(_ before: String, after: String = "") async throws -> String? {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: nil))
            return await engine.match(for: word, layout: .ukrainian).autocorrection(for: word)
        }
        let sure = try await automatic("Це дуже важлтво")
        XCTAssertEqual(sure, "важливо")
        // Known words, short words, names inside a sentence, words that read as two, a word the user
        // came back to, and slips with several equally likely fixes are left alone.
        // Відомі слова, короткі, імена посеред речення, злиті слова, слово, до якого повернулися,
        // та одруківки з кількома рівноймовірними виправленнями не чіпаємо.
        for before in ["Це було дуже цікаво", "Я так", "Ми бачили Олексаандра", "Скажи можливонам", "Він знаб"] {
            let fix = try await automatic(before)
            XCTAssertNil(fix, before)
        }
        let revisited = try await automatic("Це дуже важлтво", after: " вчора")
        XCTAssertNil(revisited)
        var settings = KeyboardDictionarySettings()
        XCTAssertTrue(settings.correctsAutomatically)
        settings.automaticCorrection = false
        XCTAssertFalse(try JSONDecoder().decode(KeyboardDictionarySettings.self, from: JSONEncoder().encode(settings)).correctsAutomatically)
        await engine.release()
    }

    // Owner, 2026-12-30: «підказці» was unknown and read as «під казці»; the case form after «при» was not
    // offered; Russian words stood high in the Ukrainian pack.
    // Власник: «підказці» було невідоме й читалося як «під казці»; відмінкова форма після «при» не
    // пропонувалася; російські слова стояли високо в українському словнику.
    func testEveryFormOfAUsedWordIsKnownAndNeighbourLanguageWordsAreRare() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        func match(_ before: String, _ after: String = "") async throws -> (KeyboardCompletionLexicon.Match, [String]) {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: nil))
            let match = await engine.match(for: word, layout: .ukrainian)
            return (match, match.choices(for: word))
        }
        let known = try await match("відмінками слів при підказці")
        XCTAssertTrue(known.0.known)
        XCTAssertFalse(known.1.contains("під казці"))
        let typing = try await match("відмінками слів при підказ")
        XCTAssertTrue(typing.1.contains("підказці"), "\(typing.1)")
        let revisited = try await match("при підказка", " і")
        XCTAssertEqual(revisited.1.dropFirst().first, "підказці")
        let index = try KeyboardLexiconIndex(url: try XCTUnwrap(KeyboardLexiconIndex.bundledURL(for: .ukrainian)))
        for word in ["конечно", "после"] {
            XCTAssertLessThan(try XCTUnwrap(index.candidate(for: word)).frequency, 2_500, word)
        }
        XCTAssertGreaterThan(try XCTUnwrap(index.candidate(for: "уже")).frequency, 5_000)
        XCTAssertTrue(index.contains("автозаміна"))
        await engine.release()
    }

    func testRevisitingOffersTheFormThePreviousWordRequires() async throws {
        let engine = KeyboardCompletionLexicon()
        let cases: [(KeyboardLayout, String, String, String, String?)] = [
            (.ukrainian, "Я піду до магазин", " завтра", "магазину", "магазині"),
            (.ukrainian, "ти знаю", " це", "знаєш", nil),
            (.ukrainian, "Вона пішов", " додому", "пішла", nil),
            (.ukrainian, "Я купив нову машина", " вчора", "машину", nil),
            (.russian, "я хочет", " спать", "хочу", nil),
            (.russian, "Мы идет", " домой", "идем", nil),
            (.russian, "Я подарю это моей мама", " завтра", "мамы", nil),
        ]
        for (layout, before, after, expected, unwanted) in cases {
            await engine.prepare(layout)
            let word = try XCTUnwrap(KeyboardWord(before: before, after: after, selection: nil))
            let match = await engine.match(for: word, layout: layout)
            // What the bar shows: the typed word and two alternatives.
            // Те, що показує смуга: набране слово й дві альтернативи.
            let visible = Array(match.choices(for: word).prefix(3))
            XCTAssertTrue(visible.contains(expected), "\(before): \(visible)")
            if let unwanted { XCTAssertFalse(visible.contains(unwanted), "\(before): \(visible)") }
        }
        await engine.release()
    }

    // Owner's chat, 2026-12-06: the subject pronoun is several words back, past adverbs and objects.
    // Чат власника: займенник-підмет стоїть за кілька слів, після прислівників і додатків.
    func testTypingAgreesWithADistantSubjectPronoun() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        let cases: [(String, String, String?)] = [
            ("ну що, ви вже зроби", "зробили", nil),
            ("вона вчора мені сказ", "сказала", "сказав"),
            ("ти зараз що роб", "робиш", "робить"),
            ("ми завтра теж пої", "поїдемо", nil),
        ]
        for (before, expected, unwanted) in cases {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: "", selection: nil))
            let visible = await engine.match(for: word, layout: .ukrainian).choices(for: word)
            XCTAssertTrue(visible.contains(expected), "\(before): \(visible)")
            if let unwanted { XCTAssertFalse(visible.contains(unwanted), "\(before): \(visible)") }
        }
        // A finite verb between the pronoun and the caret already took the subject.
        // Дієслово між займенником і курсором уже узгоджене з підметом.
        let model = try XCTUnwrap(KeyboardMorphology.bundled(for: .ukrainian))
        XCTAssertNotNil(model.subjectConstraint(in: ["ви", "вже"]))
        XCTAssertNil(model.subjectConstraint(in: ["ти", "знаєш", "що"]))
        await engine.release()
    }

    func testANounSubjectGivesTheVerbItsGenderAndNumberOnlyWhenItIsCertain() async throws {
        let model = try XCTUnwrap(KeyboardMorphology.bundled(for: .ukrainian))
        func subject(_ words: [String]) -> String? {
            switch model.subjectConstraint(in: words) {
            case .nounSubject(let number, let gender)?: "noun \(number)/\(gender)"
            case .subject(let person, let number, let gender)?: "pronoun \(person)/\(number)/\(gender)"
            default: nil
            }
        }
        XCTAssertEqual(subject(["моя", "сестра", "вчора", "мені"]), "noun sg/f")
        XCTAssertEqual(subject(["мій", "брат", "вчора"]), "noun sg/m")
        XCTAssertEqual(subject(["мої", "діти", "вчора", "до", "мене"]), "noun pl/")
        // An adverb the lexicon reads as a noun (зараз) does not take the subject's place.
        XCTAssertEqual(subject(["діти", "зараз", "у", "дворі"]), "noun pl/")
        XCTAssertEqual(subject(["зараз", "мій", "брат", "вчора"]), "noun sg/m")
        XCTAssertNil(subject(["зараз"]))
        XCTAssertNil(subject(["вчора", "часто", "мені"]))
        // The subject can stand far back: nine words before the caret.
        XCTAssertEqual(subject(["моя", "найкраща", "подруга", "з", "університету", "вчора", "ввечері", "до", "мене"]),
                       "noun sg/f")
        // A genitive modifier is skipped; the noun it belongs to is the subject.
        XCTAssertEqual(subject(["сестра", "мого", "друга", "вчора", "мені"]), "noun sg/f")
        // A pronoun still wins over a nearer noun.
        XCTAssertEqual(subject(["вона", "мій", "друг", "вчора"]), "pronoun 3/sg/f")
        // A word a preposition governs is never the subject, even where the lexicon reads it as a nominative.
        XCTAssertEqual(subject(["мій", "старший", "брат", "з", "Києва", "вчора", "мені"]), "noun sg/m")
        // A masculine noun after a verb is an object, not the subject.
        XCTAssertNil(subject(["вчора", "купила", "брат", "мені"]))
        // Not certain, so nothing is imposed: a nominative that looks like the accusative, a conjunction
        // in between or before the noun, and a finite verb that already took the subject.
        XCTAssertNil(subject(["мама", "купила", "стіл", "вчора"]))
        XCTAssertNil(subject(["мама", "і", "тато", "вчора"]))
        XCTAssertNil(subject(["мама", "і", "вчора"]))
        XCTAssertNil(subject(["сестра", "вже", "сказала", "мені"]))
        // The verb forms that fit are ranked up, the ones that do not are ranked down, without a hard penalty.
        let feminine = KeyboardMorphology.Constraint.nounSubject(number: "sg", gender: "f")
        XCTAssertEqual(model.verdict(feminine, for: "сказала"), 1)
        XCTAssertEqual(model.verdict(feminine, for: "сказав"), -1)
        XCTAssertEqual(model.verdict(feminine, for: "сказали"), -1)
        XCTAssertEqual(model.boost(feminine, candidate: "сказав"), -model.weight)
        let plural = KeyboardMorphology.Constraint.nounSubject(number: "pl", gender: "")
        XCTAssertEqual(model.verdict(plural, for: "прийшли"), 1)
        XCTAssertNotEqual(model.verdict(plural, for: "прийшла"), 1)
    }

    func testTypingOffersTheVerbThatAgreesWithANounSubject() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        for (before, expected) in [("Моя сестра вчора мені сказ", "сказала"),
                                   ("Мій брат вчора мені сказ", "сказав"),
                                   ("Моя найкраща подруга з університету вчора ввечері до мене прийш", "прийшла")] {
            let word = try XCTUnwrap(KeyboardWord(before: before, after: "", selection: nil))
            let visible = await engine.match(for: word, layout: .ukrainian).choices(for: word)
            XCTAssertTrue(visible.contains(expected), "\(before): \(visible)")
        }
        await engine.release()
    }

    func testTypingRanksTheGovernedCaseFirst() async throws {
        let engine = KeyboardCompletionLexicon()
        await engine.prepare(.ukrainian)
        let word = try XCTUnwrap(KeyboardWord(before: "Я йду до магази", after: "", selection: nil))
        let match = await engine.match(for: word, layout: .ukrainian)
        let first = try XCTUnwrap(match.completions.first)
        XCTAssertNotEqual(first, "магазині", "\(match.completions)")
        await engine.release()
    }

    // scripts/keyboard-morphology.py --fixture writes the Python analyser's readings; the phone must match.
    // Python-аналізатор записує розбори; Swift на телефоні має збігатися з ними повністю.
    func testSwiftAnalysisMatchesTheEvaluatedPythonAnalyser() throws {
        for layout in [KeyboardLayout.ukrainian, .russian] {
            let model = try XCTUnwrap(KeyboardMorphology.bundled(for: layout))
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "morphology-parity-\(layout.rawValue)",
                                                              withExtension: "json"))
            let expected = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String]])
            XCTAssertGreaterThan(expected.count, 400)
            for (word, labels) in expected {
                XCTAssertEqual(tags(model, word).sorted(), labels, "\(layout.rawValue) \(word)")
            }
        }
    }
}
