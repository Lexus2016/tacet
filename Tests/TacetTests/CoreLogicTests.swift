import XCTest
import AppKit
import SwiftUI
import Carbon.HIToolbox
@testable import Tacet

final class HotkeyCaptureTests: XCTestCase {
    func testLonePhysicalModifierIsSavedOnRelease() {
        var capture = HotkeyCapture()
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_RightCommand, modifiers: cmdKey))
        XCTAssertEqual(capture.handle(.flagsChanged, keyCode: kVK_RightCommand, modifiers: 0),
                       .init(keyCode: kVK_RightCommand, modifiers: cmdKey, label: ""))
    }

    func testModifiersDoNotPreemptTheFullCombination() {
        var capture = HotkeyCapture()
        let modifiers = controlKey | optionKey
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_Control, modifiers: controlKey))
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_Option, modifiers: modifiers))
        XCTAssertNil(capture.handle(.keyDown, keyCode: kVK_Space, modifiers: modifiers, label: "Space"))
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_Option, modifiers: controlKey))
        XCTAssertEqual(capture.handle(.keyUp, keyCode: kVK_Space, modifiers: controlKey),
                       .init(keyCode: kVK_Space, modifiers: modifiers, label: "Space"))
    }

    func testTwoPhysicalModifiersAndUnmodifiedTypingDoNotCreateAShortcut() {
        var capture = HotkeyCapture()
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_Command, modifiers: cmdKey))
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_RightCommand, modifiers: cmdKey))
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_Command, modifiers: cmdKey))
        XCTAssertNil(capture.handle(.flagsChanged, keyCode: kVK_RightCommand, modifiers: 0))
        XCTAssertNil(capture.handle(.keyDown, keyCode: kVK_ANSI_K, modifiers: 0, label: "K"))
        XCTAssertNil(capture.handle(.keyUp, keyCode: kVK_ANSI_K, modifiers: 0))
    }
}

final class HotkeyManagerTests: XCTestCase {
    private let command = NSEvent.ModifierFlags.command
    private let key = UInt16(kVK_RightCommand)

    private func manager(toggle: Bool) -> (HotkeyManager, () -> [String]) {
        let manager = HotkeyManager(identifier: 99)
        manager.watch(.command, keyCode: kVK_RightCommand)
        var events: [String] = []
        manager.onPress = { events.append("start") }
        manager.onRelease = { events.append("stop") }
        manager.onCancel = { events.append("cancel") }
        manager.togglesOnModifierRelease = { toggle }
        return (manager, { events })
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func hold(_ manager: HotkeyManager) {
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: command, at: now)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    func testShortcutRightAfterThePressCancels() {
        let (manager, events) = manager(toggle: false)
        hold(manager)
        manager.handleModifierEvent(.keyDown, keyCode: UInt16(kVK_ANSI_C), flags: command, at: now)
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: [], at: now)
        XCTAssertEqual(events(), ["start", "cancel"])
    }

    func testStrayKeyDuringSpeechKeepsTheRecording() {
        let (manager, events) = manager(toggle: false)
        hold(manager)
        manager.handleModifierEvent(.keyDown, keyCode: UInt16(kVK_Space), flags: command, at: now + 2)
        manager.handleModifierEvent(.flagsChanged, keyCode: UInt16(kVK_Shift), flags: [.command, .shift], at: now + 3)
        manager.handleModifierEvent(.flagsChanged, keyCode: UInt16(kVK_Shift), flags: command, at: now + 3)
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: [], at: now + 4)
        XCTAssertEqual(events(), ["start", "stop"])
    }

    func testClickDuringSpeechKeepsTheRecording() {
        let (manager, events) = manager(toggle: false)
        hold(manager)
        manager.handleModifierEvent(.leftMouseDown, keyCode: 0, flags: command, at: now)
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: [], at: now + 2)
        XCTAssertEqual(events(), ["start", "stop"])
    }

    func testReleaseCountsWhileTheOtherCommandIsHeld() {
        let (manager, events) = manager(toggle: false)
        hold(manager)
        manager.handleModifierEvent(.flagsChanged, keyCode: UInt16(kVK_Command), flags: command, at: now + 2)
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: command, at: now + 3)
        XCTAssertEqual(events(), ["start", "stop"])
    }

    func testToggleIgnoresClicksShortcutsAndLongHolds() {
        for interruption in [NSEvent.EventType.leftMouseDown, .keyDown] {
            let (manager, events) = manager(toggle: true)
            manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: command, at: 10)
            manager.handleModifierEvent(interruption, keyCode: 0, flags: command, at: 10.2)
            manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: [], at: 10.4)
            XCTAssertEqual(events(), [])
        }
        let (manager, events) = manager(toggle: true)
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: command, at: 10)
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: [], at: 13)
        XCTAssertEqual(events(), [])
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: command, at: 20)
        manager.handleModifierEvent(.flagsChanged, keyCode: key, flags: [], at: 20.2)
        XCTAssertEqual(events(), ["start"])
    }

    func testFunctionKeysAreNamedAndRecordedAlone() throws {
        for (code, name) in [(kVK_F1, "F1"), (kVK_F5, "F5"), (kVK_F12, "F12"), (kVK_F13, "F13")] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                       context: nil, characters: "", charactersIgnoringModifiers: "",
                                                       isARepeat: false, keyCode: UInt16(code)))
            XCTAssertEqual(HotkeyFormat.label(for: event), name)
        }
        var capture = HotkeyCapture()
        XCTAssertNil(capture.handle(.keyDown, keyCode: kVK_F5, modifiers: 0, label: "F5"))
        XCTAssertEqual(capture.handle(.keyUp, keyCode: kVK_F5, modifiers: 0), .init(keyCode: kVK_F5, modifiers: 0, label: "F5"))
    }

    func testShortcutsAppsNeedAreRefused() {
        XCTAssertFalse(HotkeyFormat.isSafe(keyCode: kVK_ANSI_A, modifiers: shiftKey))
        XCTAssertFalse(HotkeyFormat.isSafe(keyCode: kVK_ANSI_C, modifiers: cmdKey))
        XCTAssertTrue(HotkeyFormat.isSafe(keyCode: kVK_F5, modifiers: 0))
        for preset in HotkeyPreset.allCases {
            XCTAssertTrue(HotkeyFormat.isSafe(keyCode: Int(preset.keyCode), modifiers: Int(preset.modifiers)))
        }
    }
}

final class NoSpeechTests: XCTestCase {
    func testOnlyAWorkingEngineCanHearNothing() {
        let silent = Attempt(engine: "a", error: "x", latency: 0, noSpeech: true)
        let offline = Attempt(engine: "b", error: "x", latency: 0, unreachable: true)
        XCTAssertTrue(PipelineFailure(attempts: [silent]).heardNothing)
        XCTAssertFalse(PipelineFailure(attempts: [offline]).heardNothing)
        XCTAssertFalse(PipelineFailure(attempts: [offline, silent]).heardNothing)
    }
}

final class UpdateRestartGateTests: XCTestCase {
    func testWaitsForForegroundAndBackgroundDictation() {
        var gate = UpdateRestartGate()
        XCTAssertFalse(gate.reserve(isIdle: false))
        gate.activeTranscriptions = 2
        XCTAssertFalse(gate.reserve(isIdle: true))
        gate.activeTranscriptions -= 1
        XCTAssertFalse(gate.reserve(isIdle: true))
        gate.activeTranscriptions -= 1
        XCTAssertTrue(gate.reserve(isIdle: true))
    }

    func testReservesOnceAndReleasesAfterAnAbortedUpdate() {
        var gate = UpdateRestartGate()
        XCTAssertTrue(gate.reserve(isIdle: true))
        XCTAssertTrue(gate.isRestarting)
        XCTAssertFalse(gate.reserve(isIdle: true))
        gate.release()
        XCTAssertFalse(gate.isRestarting)
        XCTAssertTrue(gate.reserve(isIdle: true))
    }
}

final class LanguagePolicyTests: XCTestCase {
    private func transcript(_ text: String, language: String?, score: Double = 0.8) -> Transcript {
        Transcript(text: text, language: language, engine: "test", score: score, latency: 0)
    }

    func testUkrainianMarkers() {
        XCTAssertEqual(LanguagePolicy.cyrillicVerdict("Привіт, як справи?"), "uk")
        XCTAssertEqual(LanguagePolicy.cyrillicVerdict("Це її єдиний ґудзик"), "uk")
    }

    func testRussianMarkers() {
        XCTAssertEqual(LanguagePolicy.cyrillicVerdict("Это был съёмочный день"), "ru")
        XCTAssertEqual(LanguagePolicy.cyrillicVerdict("Съешь ещё этих мягких булок"), "ru")
    }

    func testAmbiguousCyrillicHasNoVerdict() {
        XCTAssertNil(LanguagePolicy.cyrillicVerdict("Так"))
        XCTAssertNil(LanguagePolicy.cyrillicVerdict("Добрий день"))
        // No Russian-only letters: the script check cannot decide, the
        // confidence of the second decode has to.
        XCTAssertNil(LanguagePolicy.cyrillicVerdict("Привет, как дела?"))
    }

    func testLanguageNameNormalisation() {
        XCTAssertEqual(LanguagePolicy.normalize("Ukrainian"), "uk")
        XCTAssertEqual(LanguagePolicy.normalize("uk-UA"), "uk")
        XCTAssertEqual(LanguagePolicy.normalize("RUSSIAN"), "ru")
        XCTAssertEqual(LanguagePolicy.normalize("en"), "en")
        XCTAssertNil(LanguagePolicy.normalize(nil))
    }

    func testAlternateIsChosenWhenScriptContradictsDetection() {
        let result = transcript("Привет, как дела?", language: "uk")
        XCTAssertEqual(LanguagePolicy.alternate(for: result), "ru")
    }

    func testAlternateIsChosenForAmbiguousCyrillic() {
        let result = transcript("Добрий день", language: "uk")
        XCTAssertEqual(LanguagePolicy.alternate(for: result), "ru")
    }

    func testNoSecondPassForLatinText() {
        let result = transcript("Good morning", language: "en")
        XCTAssertNil(LanguagePolicy.alternate(for: result))
    }

    func testCyrillicLettersDoNotOverrideOtherReportedLanguages() {
        for (text, language) in [("България е красива.", "bg"), ("Кыргызстандын тоолору", "ky")] {
            let result = transcript(text, language: language)
            XCTAssertNil(LanguagePolicy.alternate(for: result))
            XCTAssertNil(LanguagePolicy.alternate(for: result, expected: language))
            XCTAssertEqual(LanguagePolicy.adjustedScore(result, requested: language), result.score)
        }
    }

    func testRememberedLanguageSkipsTheSecondDecode() {
        let result = transcript("Добрий день", language: "uk")
        XCTAssertNil(LanguagePolicy.alternate(for: result, expected: "uk"))
    }

    func testRememberedLanguageIsCheckedWhenDetectionDisagrees() {
        let result = transcript("Добрий день", language: "uk")
        XCTAssertEqual(LanguagePolicy.alternate(for: result, expected: "ru"), "ru")
    }

    func testMismatchedScriptIsPenalised() {
        let russianTextDecodedAsUkrainian = transcript("Это был съёмочный день", language: "ru", score: 0.9)
        let ukrainian = transcript("Це був знімальний день", language: "uk", score: 0.85)

        let russianScore = LanguagePolicy.adjustedScore(russianTextDecodedAsUkrainian, requested: "uk")
        let ukrainianScore = LanguagePolicy.adjustedScore(ukrainian, requested: "uk")
        XCTAssertGreaterThan(ukrainianScore, russianScore)
    }
}

final class CleanupGuardTests: XCTestCase {
    func testCleanupPromptUsesSourceLanguageWithoutForcingTranslation() {
        XCTAssertEqual(TextLanguage.source(in: "короткий", reported: "uk-UA"), "uk")
        XCTAssertEqual(TextLanguage.source(in: "слово", reported: "Russian"), "ru")
        XCTAssertEqual(TextLanguage.source(in: "Її текст написано українською мовою.", reported: "unknown"), "uk")
        XCTAssertNil(TextLanguage.source(in: "OK", reported: "auto"))

        let prompt = CleanupPipeline.systemPrompt(sourceLanguage: "uk")
        XCTAssertTrue(prompt.contains("Likely source language: Ukrainian"))
        XCTAssertTrue(prompt.contains("mixed-language speech and quotations"))
        XCTAssertTrue(prompt.contains("original transcript unchanged"))
        XCTAssertTrue(CleanupPipeline.systemPrompt(sourceLanguage: nil).contains("infer its language when clear"))
    }

    func testTranslationIsRejected() {
        XCTAssertFalse(CleanupGuard.isAcceptable(
            input: "Привіт, як справи?",
            output: "Hello, how are you?"
        ))
    }

    func testTranslationWithAKnownSourceIsRejected() {
        XCTAssertFalse(CleanupGuard.isAcceptable(
            input: "Привіт, як справи?",
            output: "Hello, how are you?",
            sourceLanguage: "uk"
        ))
    }

    func testCleanupInTheRecognisedLanguageIsAccepted() {
        // Recorded 2026-12-08: with the fillers, macOS reads the phrase as Bulgarian and
        // rejected a correct cleanup of Ukrainian dictation recognised as Ukrainian.
        XCTAssertTrue(CleanupGuard.isAcceptable(
            input: "Е-е, прибери те, що, е-е, мусорне на біржі.",
            output: "Прибери те, що мусорне на біржі.",
            sourceLanguage: "uk"
        ))
    }

    func testSameLanguageCleanupIsAccepted() {
        XCTAssertTrue(CleanupGuard.isAcceptable(
            input: "привіт як справи",
            output: "Привіт, як справи?"
        ))
    }

    func testDroppedContentIsRejected() {
        let input = "This is a long dictation sentence that contains several important details and should not be shortened."
        XCTAssertFalse(CleanupGuard.isAcceptable(input: input, output: "This is a dictation."))
    }

    func testRefusalIsRejected() {
        XCTAssertFalse(CleanupGuard.isAcceptable(
            input: "Hello world",
            output: "I'm sorry, I cannot help with that."
        ))
    }

    /// The wizard's own example, and a repair like it, drop about a third of what was said.
    func testASpokenRepairMayShortenAShortDictation() {
        for (said, meant) in [
            ("Зустрінемось у вівторок, ні, у середу о третій.", "Зустрінемось у середу о третій."),
            ("Let’s meet on Tuesday, no, on Wednesday at three.", "Let’s meet on Wednesday at three."),
            ("Отправь отчёт в понедельник, нет, лучше в пятницу утром.", "Отправь отчёт в пятницу утром."),
        ] {
            XCTAssertTrue(CleanupGuard.isAcceptable(input: said, output: meant), said)
        }
    }

    func testALongDictationMayNotLoseAThird() {
        let said = String(repeating: "Ми обговорили план роботи на тиждень і строки. ", count: 6)
        XCTAssertFalse(CleanupGuard.isAcceptable(input: said, output: String(said.prefix(said.count * 6 / 10))))
    }

    func testCodeFenceIsStripped() {
        XCTAssertEqual(CleanupGuard.normalize("```\nHello world\n```"), "Hello world")
    }

    func testPreambleIsStripped() {
        XCTAssertEqual(CleanupGuard.normalize("Ось виправлений текст:\nПривіт, як справи?"),
                       "Привіт, як справи?")
    }

    func testWrappingQuotesAreStripped() {
        XCTAssertEqual(CleanupGuard.normalize("\"Hello world\""), "Hello world")
    }
}

final class PlausibilityTests: XCTestCase {
    func testKnownHallucinationsAreRejected() {
        XCTAssertFalse(Plausibility.isAcceptable("Thanks for watching!"))
        XCTAssertFalse(Plausibility.isAcceptable("Продолжение следует..."))
    }

    func testShortRealAnswerIsAccepted() {
        for phrase in ["Так", "Thank you.", "Bye", "好的", "OK"] {
            XCTAssertTrue(Plausibility.isAcceptable(phrase))
        }
    }

    func testEmptyIsRejected() {
        XCTAssertFalse(Plausibility.isAcceptable("   "))
    }

    func testNonSpeechAnnotationsAreRejected() {
        for marker in ["...", "♪", " [Music] ", "[applause]", "(music)"] {
            XCTAssertFalse(Plausibility.isAcceptable(marker))
        }
    }
}

final class SelectionEditorTests: XCTestCase {
    func testExpandedBudgetAndMarkdownBoundaries() {
        let document = String(repeating: "Параграф з текстом.\n", count: 900)
        XCTAssertTrue(SelectionEditLimits.requiresExpandedBudget(document))
        XCTAssertLessThan(document.utf8.count, SelectionEditLimits.maximumInputBytes)
        XCTAssertEqual(SelectionEditLimits.outputTokens(for: SelectionEditLimits.maximumInputBytes), 32_768)
        XCTAssertEqual(SelectionEditLimits.standardOutputTokens(for: 200), 612)
        XCTAssertEqual(SelectionEditLimits.standardOutputTokens(for: 8_000), 4_096)
        let fenced = "```text\n\(document)```"
        XCTAssertEqual(SelectionEditor.validatedAnswer(fenced, selection: document, instruction: "Translate faithfully",
                                                       expanded: true)?.text, fenced)
    }
    func testDeleteKeywordMeansRemoval() {
        XCTAssertEqual(SelectionEditor.normalize("DELETE")?.text, "")
    }

    func testEmptyAnswerIsAFailureNotADeletion() {
        XCTAssertNil(SelectionEditor.normalize("   "))
    }

    func testModelCanDeleteOnlyWithACompleteDeletionInstruction() {
        XCTAssertEqual(SelectionEditor.validatedAnswer("DELETE", selection: "some text", instruction: "Видали це.")?.text, "")
        XCTAssertEqual(SelectionEditor.validatedAnswer("DELETE", selection: "some text", instruction: "Delete it.")?.text, "")
        XCTAssertNil(SelectionEditor.validatedAnswer("DELETE", selection: "some text", instruction: "fix the spelling"))
        XCTAssertNil(SelectionEditor.validatedAnswer("DELETE", selection: "some text", instruction: "delete the final word"))
        XCTAssertNil(SelectionEditor.validatedAnswer("Fix this", selection: "some text", instruction: "fix this"))
        // Owner, 2026-12-31: words that are no command replace the selection, however long either is.
        // Слова, що не є командою, замінюють виділене, хоч яке воно довге.
        let long = String(repeating: "Довгий абзац. ", count: 60)
        for (words, selection) in [("Так", long), ("Виправ, будь ласка, рахунок.", "ок")] {
            let outcome = SelectionEditor.validatedAnswer("DICTATION", selection: selection, instruction: words)
            XCTAssertEqual(outcome?.text, words)
            XCTAssertEqual(outcome?.isDictation, true)
        }
        XCTAssertEqual(SelectionEditor.validatedAnswer("Дякую!", selection: long, instruction: "Дякую")?.isDictation, true)
        XCTAssertEqual(SelectionEditor.validatedAnswer("Привіт!", selection: long, instruction: "прибери решту")?.text, "Привіт!")
        XCTAssertNil(SelectionEditor.validatedAnswer("I’m sorry, but I can’t help with that.", selection: "текст текст", instruction: "Удалите аккаунт"))
    }

    func testWrappingQuotesAreStripped() {
        XCTAssertEqual(SelectionEditor.normalize("\"Hello\"")?.text, "Hello")
    }

    func testSpokenReplacementCanReduceASelectionToOneWord() {
        let selection = "Прошу підтвердити, що ви отримали цей лист і прочитали весь текст."
        let instruction = "Заміни на слово «Окей»."
        XCTAssertEqual(SelectionEditor.validatedAnswer("Окей", selection: selection, instruction: instruction)?.text, "Окей")
        XCTAssertNil(SelectionEditor.validatedAnswer(instruction, selection: selection, instruction: instruction))
        XCTAssertNil(SelectionEditor.validatedAnswer("C", selection: selection, instruction: "Replace with “C++”."))
        XCTAssertEqual(SelectionEditor.validatedAnswer("DELETE", selection: selection,
                                                       instruction: "Replace with “DELETE”.")?.text, "DELETE")
    }

    func testImplausibleShorteningOfExpandedDocumentIsRejected() {
        let selection = String(repeating: "word ", count: 2_000)
        XCTAssertNil(SelectionEditor.validatedAnswer("ok", selection: selection, instruction: "Translate everything", expanded: true))
    }

    func testOrdinarySelectionEditBudgetLeavesRoomForReasoning() {
        XCTAssertEqual(SelectionEditLimits.standardEditOutputTokens(for: 200), 2_148)
        XCTAssertEqual(SelectionEditLimits.standardEditOutputTokens(for: 8_000), 4_096)
    }

    func testGatewayDistinguishesIncompleteOutputFromAccountQuota() {
        let gatewayLimit = Data(#"{"error":{"code":"output_limit"}}"#.utf8)
        let accountQuota = Data(#"{"error":{"code":"plan_quota"}}"#.utf8)
        let truncated = Data(#"{"choices":[{"finish_reason":"length","message":{"content":"Partial"}}]}"#.utf8)

        for (data, status, expected) in [(gatewayLimit, 422, SelectionEditError.outputLimit),
                                         (accountQuota, 429, .quota), (truncated, 200, .outputLimit)] {
            XCTAssertThrowsError(try SelectionEditor.parseReply(data, status: status, usesGateway: true, expanded: false)) {
                XCTAssertEqual($0 as? SelectionEditError, expected)
            }
        }
    }
}

final class TranslatorTests: XCTestCase {
    func testLengthGuardAllowsChineseAcrossScripts() {
        let english = "Please confirm the meeting tomorrow."
        let chinese = "请确认明天的会议。"
        XCTAssertTrue(Translator.hasPlausibleLength(input: english, output: chinese, sourceLanguage: "en", target: "zh"))
        XCTAssertTrue(Translator.hasPlausibleLength(input: chinese, output: english, sourceLanguage: "zh", target: "en"))
        XCTAssertFalse(Translator.hasPlausibleLength(input: english, output: "好", sourceLanguage: "en", target: "zh"))
        XCTAssertEqual(Translator.languageName("hi"), "Hindi")
        XCTAssertEqual(Translator.languageName("zh"), "Simplified Chinese")
    }
    func testLanguageNames() {
        XCTAssertEqual(Translator.languageName("uk"), "Ukrainian")
        XCTAssertEqual(Translator.languageName("en"), "English")
        XCTAssertEqual(Translator.languageName("ru"), "Russian")
        XCTAssertEqual(Translator.languageName("pl"), "Polish")
    }
}

@MainActor
final class OnboardingTests: XCTestCase {
    private func tour() -> (Onboarding, UserDefaults, String) {
        let name = "ua.rawira.tacet.tests.onboarding.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (Onboarding(defaults: defaults), defaults, name)
    }

    // «Доброго ранку! Good morning!» said in one go reached the tour as Ukrainian only (owner, 26 Nov 2026).
    // «Good morning!» was labelled Russian by recognition and shown as RU (owner, 26 Nov 2026).
    func testLanguageChipFollowsTheTextWhenTheLabelContradictsItsWritingSystem() {
        XCTAssertEqual(Onboarding.heardLanguage(reported: "ru", text: "Good morning!"), "en")
        XCTAssertEqual(Onboarding.heardLanguage(reported: "uk", text: "Доброго ранку!"), "uk")
        XCTAssertEqual(Onboarding.heardLanguage(reported: "en", text: "Good morning!"), "en")
        XCTAssertEqual(Onboarding.heardLanguage(reported: "uk", text: "Guten Morgen, wie geht es dir?"), "de")
        XCTAssertEqual(Onboarding.heardLanguage(reported: "zh", text: "你好"), "zh")
        XCTAssertNil(Onboarding.heardLanguage(reported: nil, text: "Good morning!"))
        XCTAssertEqual(Onboarding.heardLanguage(reported: "de", text: ""), "de")
    }

    func testOneDictationInTwoWritingSystemsPassesTheLanguagesStep() {
        let (tour, defaults, name) = tour()
        defer { defaults.removePersistentDomain(forName: name) }
        tour.recordingStarted(); tour.advance()
        tour.delivered(.init(text: "Hello", raw: "hello")); tour.advance()
        tour.delivered(.init(text: "On Wednesday.", raw: "on wednesday")); tour.advance()
        XCTAssertEqual(tour.step, .languages)
        tour.delivered(.init(text: "Доброго ранку!", raw: "доброго ранку", language: "uk"))
        XCTAssertFalse(tour.canContinue, "One language is not enough")
        tour.delivered(.init(text: "Доброго ранку! Good morning!", raw: "доброго ранку good morning", language: "uk"))
        XCTAssertTrue(tour.canContinue)
        XCTAssertEqual(Onboarding.writingSystems(in: "Доброго ранку! Good morning! 123"), ["cyrillic", "latin"])
        XCTAssertEqual(Onboarding.writingSystems(in: "Guten Morgen, Welt"), ["latin"])
    }

    func testEveryStepNeedsItsOwnActionAndTheTourLocksDictationUntilTheEnd() {
        let (tour, defaults, name) = tour()
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(tour.isComplete)
        XCTAssertTrue(tour.blocksDictation)
        tour.windowChanged(open: true, key: true)
        XCTAssertFalse(tour.blocksDictation)
        XCTAssertTrue(tour.isPracticing)
        // Dictated text is handed to the practice field; edits replace its content.
        tour.put("one", replacingAll: false)
        XCTAssertEqual(tour.inbound?.text, "one")
        XCTAssertEqual(tour.inbound?.replacesAll, false)
        tour.windowChanged(open: true, key: false)
        XCTAssertFalse(tour.isPracticing)
        tour.windowChanged(open: true, key: true)

        tour.advance()
        XCTAssertEqual(tour.step, .key, "A step cannot be passed without doing it")
        tour.recordingStarted()
        tour.advance()
        XCTAssertEqual(tour.step, .dictate)
        tour.delivered(.init(text: "Hello", raw: "hello", pasted: true))
        tour.advance()
        // An unchanged phrase does not show correction; the second try completes the step.
        tour.delivered(.init(text: "Same", raw: "Same"))
        XCTAssertFalse(tour.canContinue)
        tour.delivered(.init(text: "On Wednesday at three.", raw: "on tuesday no on wednesday at three"))
        tour.advance()
        XCTAssertEqual(tour.step, .languages)
        tour.delivered(.init(text: "a", raw: "a", language: "en"))
        XCTAssertFalse(tour.canContinue)
        tour.delivered(.init(text: "б", raw: "б", language: "uk"))
        tour.advance()
        tour.delivered(.init(text: "a", raw: "a"))
        XCTAssertFalse(tour.canContinue, "Translation step needs a translated result")
        tour.delivered(.init(text: "Hola", raw: "Hello", translated: true))
        tour.advance()
        XCTAssertEqual(tour.step, .edit)
        tour.delivered(.init(text: "a", raw: "a"))
        XCTAssertFalse(tour.canContinue)
        tour.delivered(.init(text: "Short", raw: "Long text", edited: true))
        tour.advance()
        tour.delivered(.init(text: "Corto", raw: "Short", edited: true))
        tour.advance()
        XCTAssertEqual(tour.step, .paste)
        tour.delivered(.init(text: "a", raw: "a", pasted: true))
        XCTAssertFalse(tour.canContinue)
        tour.delivered(.init(text: "a", raw: "a", pasted: false))
        tour.advance()
        tour.note(.indicator)
        XCTAssertFalse(tour.canContinue, "Only the current step can be completed")
        tour.note(.history)
        tour.advance()
        tour.note(.indicator)
        XCTAssertTrue(tour.isLast)
        tour.advance()
        XCTAssertTrue(tour.isComplete)
        XCTAssertFalse(tour.blocksDictation)
        // The result survives a restart, and the tour can be taken again from Settings.
        XCTAssertTrue(Onboarding(defaults: defaults).isComplete)
        tour.restart()
        XCTAssertFalse(tour.isComplete)
        XCTAssertEqual(tour.step, .key)
    }

    func testAnInterruptedTourResumesAtTheSameStep() {
        let (tour, defaults, name) = tour()
        defer { defaults.removePersistentDomain(forName: name) }
        tour.recordingStarted()
        tour.advance()
        XCTAssertEqual(Onboarding(defaults: defaults).step, .dictate)
    }
}

final class AccountPlanTests: XCTestCase {
    func testFreeMinutesAreOneTimeAndPaidMinutesRenewMonthly() throws {
        func plan(_ json: String) throws -> AccountPlan { try JSONDecoder().decode(AccountPlan.self, from: Data(json.utf8)) }
        let free = try plan(#"{"plan":"free","audioPeriod":"once","audioResetsAt":null,"resetsAt":"2026-12-01T00:00:00Z","limits":{"priceCents":0,"audioSeconds":6000,"textTokens":1000000,"devices":2},"used":{"audioSeconds":6000,"textTokens":15},"deviceAllowed":true,"canSwitch":false,"available":[]}"#)
        XCTAssertTrue(free.isOneTime)
        XCTAssertTrue(free.hasExhaustedAllowance)
        XCTAssertEqual(free.audioRemaining, 0)
        XCTAssertNil(free.renewalDate)
        let paid = try plan(#"{"plan":"pro","audioPeriod":"month","audioResetsAt":"2026-12-01T00:00:00.000Z","resetsAt":"2026-12-01T00:00:00Z","limits":{"priceCents":999,"audioSeconds":120000,"textTokens":20000000,"devices":8},"used":{"audioSeconds":60,"textTokens":20000000},"deviceAllowed":true,"canSwitch":false,"available":[]}"#)
        XCTAssertFalse(paid.isOneTime)
        // The text figure is an internal guard and never marks the plan as used up for the user.
        XCTAssertFalse(paid.hasExhaustedAllowance)
        XCTAssertEqual(paid.renewalDate?.formatted(.iso8601), "2026-12-01T00:00:00Z")
    }

    func testVoiceEditsTakeAtMostAThousandWords() {
        XCTAssertFalse(SelectionEditLimits.isTooLong(String(repeating: "слово ", count: 1000)))
        XCTAssertTrue(SelectionEditLimits.isTooLong(String(repeating: "слово ", count: 1001)))
        XCTAssertFalse(SelectionEditLimits.isTooLong(String(repeating: "字", count: 1998)))
        XCTAssertTrue(SelectionEditLimits.isTooLong(String(repeating: "字", count: 2002)))
    }
}

@MainActor
final class AppPresentationTests: XCTestCase {
    func testDockAndAboutShowThePackagedIcon() throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
        let bundled = try XCTUnwrap(NSImage(contentsOf: file))
        XCTAssertEqual(TacetIcon.image.tiffRepresentation, bundled.tiffRepresentation)

        let reference = try iconPixels(bundled)
        let dock = try iconPixels(NSApp.applicationIconImage)
        let meanDifference = zip(reference, dock).reduce(0.0) { sum, pixels in
            sum + Double(abs(Int(pixels.0) - Int(pixels.1)))
        } / Double(reference.count)
        XCTAssertLessThan(meanDifference, 3, "Dock generated a visibly different icon")
    }

    func testMenuBarMarksUseSystemTint() {
        for mark in MenuBarMark.allCases {
            XCTAssertTrue(mark.image.isTemplate)
            XCTAssertEqual(mark.image.size, NSSize(width: 21, height: 15))
        }
    }

    func testPreviewDoesNotDismissAnActiveRecording() async throws {
        let hud = HUDController.shared
        defer { hud.hide() }
        hud.showRecording(theme: .glass)
        let window = try XCTUnwrap(hud.previewWindow)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.alphaValue, 1)

        hud.preview()
        try await Task.sleep(for: .milliseconds(3_300))
        XCTAssertTrue(hud.previewWindow?.isVisible == true)
    }

    func testWaveformShowsQuietSpeechAndResetsWhenStopped() async throws {
        XCTAssertEqual(AudioCaptureService.meterLevel(forPeak: 0), 0)
        XCTAssertEqual(AudioCaptureService.meterLevel(forPeak: .nan), 0)
        XCTAssertEqual(AudioCaptureService.meterLevel(forPeak: 1), 1)

        let waveform = WaveformModel(barCount: 5)
        defer { waveform.stop() }
        waveform.start()
        waveform.setLevel(AudioCaptureService.meterLevel(forPeak: 0.01))
        XCTAssertGreaterThan(waveform.heights.max() ?? 0, 2.0 / 22.0)

        waveform.setLevel(0)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertLessThan(waveform.heights.max() ?? 1, 2.0 / 22.0)
        waveform.stop()
        XCTAssertTrue(waveform.heights.allSatisfy { $0 == 0 })
    }

    /// The panel is transparent, so any shadow still visible at its edge is cut into a rectangle
    /// (a pale box around the capsule on a light desktop). Every pixel on the border must be clear.
    @MainActor
    func testIndicatorShadowFadesOutBeforeThePanelEdge() throws {
        for theme in IndicatorTheme.allCases {
            let model = HUDModel()
            model.title = "Not transcribed, recording kept"
            model.symbol = "exclamationmark.triangle.fill"
            model.tint = .orange
            model.theme = theme
            let hosting = NSHostingView(rootView: IndicatorView(model: model))
            hosting.appearance = NSAppearance(named: theme == .light ? .aqua : .darkAqua)
            hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
            hosting.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)

            var strongest = 0.0
            for x in 0..<bitmap.pixelsWide {
                for y in [0, bitmap.pixelsHigh - 1] {
                    strongest = max(strongest, Double(bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0))
                }
            }
            for y in 0..<bitmap.pixelsHigh {
                for x in [0, bitmap.pixelsWide - 1] {
                    strongest = max(strongest, Double(bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0))
                }
            }
            XCTAssertLessThan(strongest, 0.01, "\(theme.title): shadow is still visible at the panel edge")
        }
    }

    /// The panel is larger than the capsule and sticks out past the usable screen area, so this checks
    /// on a real window that AppKit does not push it back and the capsule keeps its 15 pt gap to the edge.
    @MainActor
    func testIndicatorCapsuleKeepsItsGapToTheScreenEdgeAtBothPositions() throws {
        let settings = AppSettings.shared
        let hud = HUDController.shared
        let original = settings.indicatorPosition
        defer {
            settings.indicatorPosition = original
            hud.hide()
        }
        for position in ["top", "bottom"] {
            settings.indicatorPosition = position
            hud.hide()
            hud.showProcessing(theme: .glass)
            XCTAssertFalse(hud.panels.isEmpty, "\(position): no indicator panel was created")
            for (displayID, panel) in hud.panels {
                let screen = try XCTUnwrap(NSScreen.screens.first {
                    ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
                })
                let visible = screen.visibleFrame
                if position == "top" {
                    XCTAssertEqual(panel.frame.maxY - HUDMetrics.topInset, visible.maxY - HUDMetrics.edgeGap,
                                   accuracy: 0.5, "top: the capsule moved")
                } else {
                    XCTAssertEqual(panel.frame.minY + HUDMetrics.bottomInset, visible.minY + HUDMetrics.edgeGap,
                                   accuracy: 0.5, "bottom: the capsule moved")
                }
                XCTAssertEqual(panel.frame.midX, visible.midX, accuracy: 0.5, "\(position): not centred")
            }
        }
    }

    func testProcessingIndicatorClosesImmediatelyOnSuccessAndStaysVisibleOnError() {
        let hud = HUDController.shared
        defer { hud.hide() }

        hud.showProcessing(theme: .glass)
        XCTAssertTrue(hud.previewWindow?.isVisible == true)
        hud.finish(error: nil)
        XCTAssertFalse(hud.previewWindow?.isVisible == true)

        hud.showProcessing(theme: .glass)
        hud.finish(error: "Not transcribed, recording kept")
        XCTAssertTrue(hud.previewWindow?.isVisible == true)
        XCTAssertEqual(hud.previewWindow?.alphaValue, 1)
    }

    func testLiveIndicatorOrdersEveryDisplayAndDoesNotReappearAfterHiding() async throws {
        let hud = HUDController.shared
        defer { hud.hide() }
        hud.showRecording(theme: .glass)

        for screen in NSScreen.screens {
            let id = try XCTUnwrap(screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            let panel = try XCTUnwrap(hud.panels[id.uint32Value])
            XCTAssertTrue(panel.isVisible)
            XCTAssertTrue(panel.collectionBehavior.contains([.canJoinAllSpaces, .canJoinAllApplications]))
            XCTAssertEqual(panel.frame.midX, screen.visibleFrame.midX, accuracy: 1)
            panel.orderOut(nil)
        }

        let workspace = NSWorkspace.shared
        workspace.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: workspace)
        XCTAssertTrue(hud.panels.values.allSatisfy(\.isVisible))
        hud.hide()
        try await Task.sleep(for: .milliseconds(650))
        XCTAssertFalse(hud.panels.values.contains(where: \.isVisible))
    }

    private func iconPixels(_ image: NSImage) throws -> [UInt8] {
        let side = 48
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let rect = NSRect(x: 0, y: 0, width: side, height: side)
        context.cgContext.clear(rect)
        image.draw(in: rect)
        let data = try XCTUnwrap(bitmap.bitmapData)
        return Array(UnsafeBufferPointer(start: data, count: side * side * 4))
    }
}

final class AudioChunkTests: XCTestCase {
    private func makeClip(seconds: Double) -> AudioClip {
        let count = Int(seconds * 16_000)
        let samples = (0..<count).map { Float(sin(Double($0) * 0.01) * 0.2) }
        return AudioClip(url: URL(fileURLWithPath: "/tmp/tacet-none.wav"),
                         duration: seconds,
                         samples: samples)
    }

    func testShortAudioIsNotSplit() {
        let clip = makeClip(seconds: 5)
        XCTAssertEqual(clip.chunked(seconds: 10).count, 1)
    }

    func testLongAudioIsSplitIntoPieces() {
        let clip = makeClip(seconds: 30)
        let chunks = clip.chunked(seconds: 10)

        defer { chunks.forEach { try? FileManager.default.removeItem(at: $0.url) } }
        XCTAssertGreaterThanOrEqual(chunks.count, 3)
        XCTAssertEqual(chunks.reduce(0) { $0 + $1.samples.count }, clip.samples.count)
        for chunk in chunks {
            XCTAssertGreaterThan(chunk.duration, 0)
            XCTAssertLessThanOrEqual(chunk.duration, 10)
        }
    }

    func testLongRecordingCannotReturnAnOversizedTail() {
        let samples = [Float](repeating: 0.2, count: 601 * 16_000)
        let clip = AudioClip(url: URL(fileURLWithPath: "/tmp/tacet-original.wav"), duration: 601, samples: samples)
        let chunks = clip.chunked(seconds: 480)
        defer { chunks.filter { $0.url != clip.url }.forEach { try? FileManager.default.removeItem(at: $0.url) } }
        XCTAssertEqual(chunks.count, 2)
        XCTAssertTrue(chunks.allSatisfy { $0.duration <= 480 && $0.url != clip.url })
        XCTAssertEqual(chunks.reduce(0) { $0 + $1.samples.count }, samples.count)
    }
}

final class WavRepairTests: XCTestCase {
    func testValidTrailingMetadataIsPreserved() throws {
        let wave = makeWave(audio: Data(repeating: 16, count: 8), trailing: Data("LIST\u{04}\0\0\0INFO".utf8))
        try withTemporaryFile(wave) { url in
            XCTAssertFalse(WavRepair.repairIfNeeded(url: url))
            XCTAssertEqual(try Data(contentsOf: url), wave)
        }
    }

    func testInterruptedPCMHeaderIsRecovered() throws {
        let complete = makeWave(audio: Data(repeating: 16, count: 20), ancillary: Data("JUNK\u{04}\0\0\0data".utf8))
        var interrupted = complete
        interrupted.replaceSubrange(4..<8, with: [0, 0, 0, 0])
        interrupted.replaceSubrange(52..<56, with: [0, 0, 0, 0])
        try withTemporaryFile(interrupted) { url in
            XCTAssertTrue(WavRepair.repairIfNeeded(url: url))
            XCTAssertEqual(try Data(contentsOf: url), complete)
        }
    }

    func testNonWavInputIsNeverModified() throws {
        let bytes = Data(("not a waveform with a data marker " + String(repeating: "a", count: 40)).utf8)
        try withTemporaryFile(bytes) { url in
            XCTAssertFalse(WavRepair.repairIfNeeded(url: url))
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    private func makeWave(audio: Data, ancillary: Data = Data(), trailing: Data = Data()) -> Data {
        let format = Data([1, 0, 1, 0, 128, 62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0])
        let body = Data("WAVEfmt \u{10}\0\0\0".utf8) + format + ancillary + Data("data".utf8)
            + size(audio.count) + audio + trailing
        return Data("RIFF".utf8) + size(body.count) + body
    }

    private func size(_ value: Int) -> Data {
        withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) }
    }

    private func withTemporaryFile(_ data: Data, run: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        try run(url)
    }
}
