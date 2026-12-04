import XCTest
import SwiftUI
@testable import Tacet

@MainActor
final class MobileOnboardingTests: XCTestCase {
    func testCompactOnboardingScreens() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for language in ["uk", "en"] {
            for step in MobileOnboarding.Step.allCases {
                let model = tour(step: step)
                let screen = MobileOnboardingView(tour: model, session: .shared)
                    .environment(\.locale, Locale(identifier: language))
                let host = UIHostingController(rootView: screen)
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
                window.rootViewController = host
                window.isHidden = false
                host.view.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(120))
                let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
                let image = renderer.image { _ in
                    XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
                }
                let attachment = XCTAttachment(image: image)
                attachment.name = "wizard-\(language)-\(step.rawValue)"
                attachment.lifetime = .keepAlways
                add(attachment)
                window.isHidden = true
            }
        }
    }

    func testPreviouslyInstalledSoloWaitsForExplicitRepair() async throws {
        let key = "solo.primaryInstalled"
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: key)
        defer { defaults.set(previous, forKey: key) }
        try XCTSkipIf(ParakeetRecognizer.shared.isConfigured(), "Requires a device without the primary model.")
        defaults.set(true, forKey: key)
        let solo = SoloDownload.shared
        let asksForMobileData = await solo.startIfAppropriate(connected: true, canAsk: true)
        XCTAssertFalse(asksForMobileData)
        XCTAssertNil(solo.startAfterLimit())
        XCTAssertEqual(solo.phase, .absent)
    }

    private func tour(step: MobileOnboarding.Step = .keyboard) -> MobileOnboarding {
        let defaults = UserDefaults(suiteName: "tour-\(UUID().uuidString)")!
        let tour = MobileOnboarding(defaults: defaults)
        if step != .keyboard { tour.preview(step, sample: nil) }
        return tour
    }

    func testKeyboardConfirmationPersistsPracticeAndDictationLanguages() throws {
        let name = "tour-language-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let tour = MobileOnboarding(defaults: defaults)
        XCTAssertFalse(tour.canContinue)
        tour.confirmKeyboard(.polish)
        tour.recordKeyboardUse(.hindi)
        tour.recordKeyboardUse(.hindi)
        let reopened = MobileOnboarding(defaults: defaults)
        XCTAssertTrue(reopened.canContinue)
        XCTAssertEqual(reopened.typingLayout, .polish)
        XCTAssertEqual(reopened.usedLayouts, [.polish, .hindi])
    }

    func testEachStepFinishesOnlyWithItsOwnAction() {
        let t = tour(step: .dictate)
        t.delivered(DictationDelivery(text: "", raw: "", language: nil))
        XCTAssertFalse(t.canContinue)
        t.delivered(DictationDelivery(text: "Hello", raw: "hello", language: "en"))
        XCTAssertTrue(t.canContinue)

        let correct = tour(step: .correct)
        correct.delivered(DictationDelivery(text: "Same.", raw: "Same.", language: "en"))
        XCTAssertFalse(correct.canContinue)
        // A phrase that needed no correction still passes on the second try.
        correct.delivered(DictationDelivery(text: "Same too.", raw: "Same too.", language: "en"))
        XCTAssertTrue(correct.canContinue)

        let translate = tour(step: .translate)
        translate.delivered(DictationDelivery(text: "Hola", raw: "Hello", language: "en"))
        XCTAssertFalse(translate.canContinue)
        translate.delivered(DictationDelivery(text: "Hola", raw: "Hello", language: "en", translated: true))
        XCTAssertTrue(translate.canContinue)

        let edit = tour(step: .edit)
        edit.delivered(DictationDelivery(text: "Short.", raw: "Make it shorter", language: "en", edited: true))
        XCTAssertTrue(edit.canContinue)
    }

    func testLanguagesStepNeedsTwoLanguagesOrASecondTry() {
        let t = tour(step: .languages)
        t.delivered(DictationDelivery(text: "Good morning!", raw: "Good morning!", language: "en"))
        XCTAssertFalse(t.canContinue)
        t.delivered(DictationDelivery(text: "¡Buenos días!", raw: "¡Buenos días!", language: "es"))
        XCTAssertTrue(t.canContinue)
    }

    func testTypingStepPassesOnlyWhenTheTypoWasReplacedByTheFix() {
        let t = tour(step: .typing)
        t.configureTyping(layouts: [.ukrainian, .english])
        XCTAssertEqual(t.typoSample, "Приввіт")
        t.practiceChanged("Приввіт")
        XCTAssertFalse(t.canContinue)
        t.practiceChanged("")
        XCTAssertFalse(t.canContinue)
        t.practiceChanged("Привіт")
        XCTAssertTrue(t.canContinue)

        let english = tour(step: .typing)
        english.configureTyping(layouts: [.english, .german])
        XCTAssertEqual(english.typoSample, "Helo")
        english.practiceChanged("Hello")
        XCTAssertTrue(english.canContinue)
    }

    func testTourCompletesOnlyAfterTheLastStepAndResumesWhereItStopped() {
        let defaults = UserDefaults(suiteName: "tour-\(UUID().uuidString)")!
        let t = MobileOnboarding(defaults: defaults)
        XCTAssertFalse(t.isComplete)
        t.advance()                      // blocked: the first step is not done
        XCTAssertEqual(t.step, .keyboard)
        t.note(.keyboard)
        t.advance()
        XCTAssertEqual(t.step, .session)
        // A new instance resumes at the saved step.
        XCTAssertEqual(MobileOnboarding(defaults: defaults).step, .session)
        t.preview(.typing, sample: nil)
        t.note(.typing)
        t.advance()
        XCTAssertTrue(t.isComplete)
        XCTAssertTrue(MobileOnboarding(defaults: defaults).isComplete)
        t.restart()
        XCTAssertFalse(t.isComplete)
    }

    func testConsentIsExplicitAndRevocable() {
        let saved = MobileConsent.isGiven
        defer { saved ? MobileConsent.give() : MobileConsent.withdraw() }
        MobileConsent.withdraw()
        XCTAssertFalse(MobileConsent.isGiven)
        MobileConsent.give()
        XCTAssertTrue(MobileConsent.isGiven)
        MobileConsent.withdraw()
        XCTAssertFalse(MobileConsent.isGiven)
        XCTAssertEqual(MobileDictationError.consentRequired.errorDescription != nil, true)
    }

    func testReturningToSignInPreservesTheUnfinishedPracticeStep() {
        let defaults = UserDefaults(suiteName: "tour-reauth-\(UUID().uuidString)")!
        let t = MobileOnboarding(defaults: defaults)
        t.preview(.dictate, sample: nil)
        t.screenChanged(visible: true)
        t.screenChanged(visible: false)
        let resumed = MobileOnboarding(defaults: defaults)
        XCTAssertEqual(resumed.step, .dictate)
        XCTAssertFalse(resumed.isComplete)
        XCTAssertFalse(resumed.canContinue)
    }

    func testTrainingTranslationIsOffExceptForItsOwnExerciseAndPreservesTheUsersSetting() {
        let defaults = UserDefaults(suiteName: "tour-translation-\(UUID().uuidString)")!
        defaults.set(true, forKey: MobilePreferences.translateToLayout)
        let t = MobileOnboarding(defaults: defaults)
        t.preview(.dictate, sample: nil)
        t.screenChanged(visible: true)
        XCTAssertFalse(MobileOnboarding.translationEnabled(preference: true, defaults: defaults))
        t.preview(.languages, sample: nil)
        XCTAssertFalse(MobileOnboarding.translationEnabled(preference: true, defaults: defaults))
        t.preview(.translate, sample: nil)
        XCTAssertFalse(MobileOnboarding.translationEnabled(preference: true, defaults: defaults))
        t.translatesToLayout = true
        XCTAssertTrue(MobileOnboarding.translationEnabled(preference: false, defaults: defaults))
        t.preview(.edit, sample: nil)
        XCTAssertFalse(MobileOnboarding.translationEnabled(preference: true, defaults: defaults))
        t.screenChanged(visible: false)
        XCTAssertTrue(MobileOnboarding.translationEnabled(preference: true, defaults: defaults))
        XCTAssertFalse(MobileOnboarding.translationEnabled(preference: false, defaults: defaults))
        XCTAssertTrue(defaults.bool(forKey: MobilePreferences.translateToLayout))
    }

    func testTranslationExerciseResumesWithItsSwitchOff() {
        let defaults = UserDefaults(suiteName: "tour-translation-resume-\(UUID().uuidString)")!
        let t = MobileOnboarding(defaults: defaults)
        t.preview(.translate, sample: nil)
        t.screenChanged(visible: true)
        t.translatesToLayout = true
        let resumed = MobileOnboarding(defaults: defaults)
        resumed.screenChanged(visible: true)
        XCTAssertEqual(resumed.step, .translate)
        XCTAssertFalse(MobileOnboarding.translationEnabled(preference: true, defaults: defaults))
    }

    func testRussianOnlyTypingExerciseUsesAnAvailableLayout() {
        let t = tour(step: .typing)
        t.configureTyping(layouts: [.russian])
        XCTAssertEqual(t.typingLayout, .russian)
        XCTAssertEqual(t.typoSample, "Приввет")
        t.practiceChanged("Привет")
        XCTAssertTrue(t.canContinue)
    }

    func testPracticeFieldEnablesSuggestionsAndActuallyDismissesItsKeyboard() async throws {
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let scene = try XCTUnwrap(previous?.windowScene)
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: PracticeTextView(
            text: .constant("Приввіт"), selectAll: 0, focus: false, allowsSuggestions: true
        ))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        controller.view.layoutIfNeeded()
        func textView(in view: UIView) -> UITextView? {
            if let text = view as? UITextView { return text }
            return view.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        let field = try XCTUnwrap(textView(in: controller.view))
        XCTAssertEqual(field.autocorrectionType, .yes)
        XCTAssertEqual(field.spellCheckingType, .yes)
        field.becomeFirstResponder()
        XCTAssertTrue(field.isFirstResponder)
        controller.rootView = PracticeTextView(text: .constant("Приввіт"), selectAll: 0, focus: false,
                                               dismissal: 1, allowsSuggestions: true)
        // SwiftUI and keyboard notifications settle asynchronously; await the state with a finite deadline.
        // SwiftUI й повідомлення клавіатури обробляються асинхронно; очікуємо стан лише до визначеної межі.
        for _ in 0..<40 {
            if !field.isFirstResponder { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertFalse(field.isFirstResponder)
    }
}
