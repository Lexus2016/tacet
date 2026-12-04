import Foundation

/// What one dictation produced, for the first-run tour to read.
/// Що дало одне диктування, щоб знайомство могло це прочитати.
struct DictationDelivery: Equatable {
    var id = UUID()
    var text: String
    var raw: String
    var language: String?
    var translated = false
    var edited = false
}

/// The user's agreement that audio and selected text go to third-party AI models through Tacet.
/// Nothing is sent before it is given (App Store Review Guideline 5.1.2(i)).
/// Згода користувача на те, що звук і виділений текст через Tacet передаються стороннім моделям ШІ.
/// До неї нічого не надсилається.
enum MobileConsent {
    static let key = "consent.thirdPartyAI.v1"
    static var isGiven: Bool { UserDefaults.standard.bool(forKey: key) }
    static func give() { UserDefaults.standard.set(true, forKey: key) }
    static func withdraw() { UserDefaults.standard.set(false, forKey: key) }
}

/// Mandatory first-run tour on the iPhone: each mode is done once by the user in a practice field.
/// Voice features stay locked until the last step is finished.
/// Обов'язкове знайомство на iPhone: кожен режим користувач один раз виконує сам у тренувальному полі.
/// Голосові функції заблоковані, доки не пройдено останній крок.
@MainActor
final class MobileOnboarding: ObservableObject {
    enum Step: Int, CaseIterable, Identifiable {
        case keyboard, session, dictate, correct, languages, translate, edit, translateSelection, typing
        var id: Int { rawValue }
    }

    static let shared = MobileOnboarding()
    /// Raised when a later version adds a step, so current users see it too.
    /// Збільшується, коли наступна версія додає крок, щоб його побачили й чинні користувачі.
    nonisolated static let version = 1
    /// The misspelled word of the typing step and its fix, chosen from the layouts the user has.
    /// Слово з помилкою для кроку про набір і його виправлення, залежно від розкладок користувача.
    static let typo = "Приввіт"
    static let correction = "Привіт"
    @Published private(set) var typoPair: (typo: String, correction: String) = (typo, correction)
    @Published private(set) var typingLayout = KeyboardLayout.ukrainian
    var typoSample: String { typoPair.typo }

    func configureTyping(layouts: [KeyboardLayout]) {
        let selected = [KeyboardLayout.ukrainian, .english, .russian].first(where: layouts.contains)
            ?? layouts.first ?? .english
        typingLayout = selected
        switch selected {
        case .ukrainian: typoPair = (Self.typo, Self.correction)
        case .english: typoPair = ("Helo", "Hello")
        case .russian: typoPair = ("Приввет", "Привет")
        case .german: typoPair = ("Halol", "Hallo")
        case .spanish: typoPair = ("Holaa", "Hola")
        case .french: typoPair = ("Bonjor", "Bonjour")
        case .italian: typoPair = ("Ciaoo", "Ciao")
        case .polish: typoPair = ("Cześc", "Cześć")
        case .portuguese: typoPair = ("Obigado", "Obrigado")
        case .dutch: typoPair = ("Bednakt", "Bedankt")
        case .swedish: typoPair = ("Hejj", "Hej")
        case .czech: typoPair = ("Ahojj", "Ahoj")
        case .hindi: typoPair = ("भारतत", "भारत")
        case .chinesePinyin: typoPair = ("", "你好")
        }
    }
    private static let practiceLayoutKey = "onboarding.practiceLayout"
    private static let usedLayoutsKey = "keyboard.usedLayouts"
    @Published private(set) var usedLayouts: Set<KeyboardLayout>

    nonisolated private static let doneKey = "onboarding.ios.version"
    nonisolated private static let stepKey = "onboarding.ios.step"
    nonisolated private static let openKey = "onboarding.ios.open"
    nonisolated private static let translationKey = "onboarding.ios.translation"

    @Published var translatesToLayout = false {
        didSet { defaults.set(translatesToLayout, forKey: Self.translationKey) }
    }

    @Published private(set) var isComplete: Bool
    @Published private(set) var step: Step
    @Published private(set) var finished: Set<Step> = []
    @Published private(set) var last: DictationDelivery?
    @Published private(set) var languages: [String] = []
    @Published private(set) var attempts = 0

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        usedLayouts = Set((defaults.stringArray(forKey: Self.usedLayoutsKey) ?? []).compactMap(KeyboardLayout.init(rawValue:)))
        isComplete = defaults.integer(forKey: Self.doneKey) >= Self.version
        step = Step(rawValue: defaults.integer(forKey: Self.stepKey)) ?? .keyboard
        if let code = defaults.string(forKey: Self.practiceLayoutKey), let layout = KeyboardLayout(rawValue: code) {
            configureTyping(layouts: [layout])
            note(.keyboard)
        }
    }

    var canContinue: Bool { finished.contains(step) }
    var isLast: Bool { step == Step.allCases.last }

    /// Requests made during the tour are marked so the gateway does not charge them to the plan.
    /// Запити під час знайомства позначаються, щоб шлюз не списував їх із тарифу.
    nonisolated static var isRunning: Bool {
        UserDefaults.standard.integer(forKey: doneKey) < version && UserDefaults.standard.bool(forKey: openKey)
    }

    func screenChanged(visible: Bool) {
        translatesToLayout = false
        defaults.set(visible && !isComplete, forKey: Self.openKey)
    }

    /// Training owns its translation switch; the user's preference is never changed.
    /// У навчання окремий перемикач перекладу; налаштування користувача не змінюється.
    nonisolated static func translationEnabled(preference: Bool, defaults: UserDefaults = .standard) -> Bool {
        let running = defaults.integer(forKey: doneKey) < version && defaults.bool(forKey: openKey)
        guard running else { return preference }
        return defaults.integer(forKey: stepKey) == Step.translate.rawValue && defaults.bool(forKey: translationKey)
    }

    func confirmKeyboard(_ layout: KeyboardLayout) {
        if step == .typing && typingLayout != layout { finished.remove(.typing) }
        defaults.set(layout.rawValue, forKey: Self.practiceLayoutKey)
        configureTyping(layouts: [layout])
        recordKeyboardUse(layout)
        note(.keyboard)
    }

    /// Model downloads use only languages chosen in Tacet or used for Tacet dictation.
    /// Для завантаження моделей враховуємо мови, вибрані в Tacet або використані для його диктування.
    func recordKeyboardUse(_ layout: KeyboardLayout) {
        guard !usedLayouts.contains(layout) else { return }
        usedLayouts.insert(layout)
        defaults.set(usedLayouts.map(\.rawValue).sorted(), forKey: Self.usedLayoutsKey)
    }

    func note(_ step: Step) {
        guard !isComplete, self.step == step else { return }
        finished.insert(step)
    }

    func delivered(_ delivery: DictationDelivery) {
        guard !isComplete, last?.id != delivery.id else { return }
        last = delivery
        attempts += 1
        if let language = TextLanguage.consistent(delivery.language, with: delivery.text),
           !languages.contains(language) { languages.append(language) }
        switch step {
        case .keyboard, .session, .typing: break
        case .dictate: if !delivery.text.isEmpty { finished.insert(.dictate) }
        // A clean phrase may need no correction; the second try completes the step either way.
        // Чиста фраза може не потребувати виправлень; друга спроба завершує крок у будь-якому разі.
        case .correct: if delivery.text != delivery.raw || attempts >= 2 { finished.insert(.correct) }
        // Recognition names one language per recording, so two writing systems in one text count as two languages.
        // Розпізнавання дає одну мову на запис, тож дві писемності в одному тексті зараховуються як дві мови.
        case .languages:
            if languages.count >= 2 || TextLanguage.writingSystems(in: delivery.text).count >= 2 || attempts >= 2 {
                finished.insert(.languages)
            }
        case .translate: if delivery.translated { finished.insert(.translate) }
        case .edit, .translateSelection: if delivery.edited { finished.insert(step) }
        }
    }

    /// The typing step passes when the typo was replaced with the corrected word.
    /// Крок про набір пройдено, коли слово з помилкою замінено виправленим.
    func practiceChanged(_ text: String) {
        guard step == .typing, !finished.contains(.typing) else { return }
        let words = text.split(whereSeparator: { !$0.isLetter }).map(String.init)
        if words.contains(where: { $0.caseInsensitiveCompare(typoPair.correction) == .orderedSame }),
           !words.contains(where: { $0.caseInsensitiveCompare(typoPair.typo) == .orderedSame }) {
            finished.insert(.typing)
        }
    }

    /// For the App Review account only: the gateway marks it, and it may leave the tour unfinished.
    /// Лише для акаунта рецензента App Review: шлюз його позначає, і він може залишити знайомство незавершеним.
    func skip() {
        isComplete = true
        defaults.set(Self.version, forKey: Self.doneKey)
        defaults.set(false, forKey: Self.openKey)
    }

    func advance() {
        guard canContinue else { return }
        if let next = Step(rawValue: step.rawValue + 1) {
            move(to: next)
        } else {
            isComplete = true
            defaults.set(Self.version, forKey: Self.doneKey)
            defaults.set(false, forKey: Self.openKey)
        }
    }

    func back() {
        if let previous = Step(rawValue: step.rawValue - 1) { move(to: previous) }
    }

    /// From Settings: walk through the tour again. / Із налаштувань: пройти знайомство ще раз.
    func restart() {
        defaults.set(0, forKey: Self.doneKey)
        isComplete = false
        finished = []
        move(to: .keyboard)
    }

    /// For rendering a step in screenshots and UI checks. / Для відтворення кроку на знімках і в перевірках інтерфейсу.
    func preview(_ step: Step, sample: DictationDelivery?) {
        isComplete = false
        finished = Set(Step.allCases.filter { $0.rawValue < step.rawValue })
        move(to: step)
        if let sample { delivered(sample) }
    }

    private func move(to next: Step) {
        translatesToLayout = false
        step = next
        last = nil
        languages = []
        attempts = 0
        defaults.set(next.rawValue, forKey: Self.stepKey)
    }
}
