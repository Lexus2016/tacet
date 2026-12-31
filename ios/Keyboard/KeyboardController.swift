import CoreHaptics
import UIKit

/// A letter key drawn as a plain view with a label. `UIButton.Configuration` re-renders its
/// background and attributed title on every highlight and title change; a Time Profiler run on an
/// iPhone 15 Pro put that system work at ~10 ms of main-thread time per keystroke.
/// Літерна клавіша: звичайна view з написом. `UIButton.Configuration` перемальовує тло й
/// атрибутований заголовок при кожному натисканні та зміні тексту; запис Time Profiler на
/// iPhone 15 Pro показав ~10 мс головного потоку на кожне натискання для цієї системної роботи.
private final class TypingKey: UIButton {
    private let face = UIView()
    /// Signs the key gives when held: the plain one top right, the Shift one top left.
    /// Знаки, які клавіша дає при утриманні: звичайний праворуч угорі, знак із Shift ліворуч.
    var hints: (plain: String?, shifted: String?) = (nil, nil) {
        didSet {
            for (index, text) in [hints.plain, hints.shifted].enumerated() {
                if hintLabels.count <= index {
                    let label = UILabel()
                    label.font = .systemFont(ofSize: 9.5, weight: .medium)
                    label.textColor = .secondaryLabel
                    label.isUserInteractionEnabled = false
                    label.isAccessibilityElement = false
                    addSubview(label)
                    hintLabels.append(label)
                }
                hintLabels[index].text = text
            }
            setNeedsLayout()
        }
    }
    private var hintLabels: [UILabel] = []
    var faceInset: CGFloat {
        didSet { if faceInset != oldValue { setNeedsLayout() } }
    }

    init(title: String, color: UIColor, inset: CGFloat) {
        faceInset = inset
        super.init(frame: .zero)
        face.isUserInteractionEnabled = false
        face.backgroundColor = color
        face.layer.cornerRadius = 7
        face.layer.cornerCurve = .continuous
        insertSubview(face, at: 0)
        setTitle(title, for: .normal)
        setTitleColor(.label, for: .normal)
        titleLabel?.font = .systemFont(ofSize: 23, weight: .regular)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        face.frame = bounds.insetBy(dx: 0, dy: faceInset)
        for (index, label) in hintLabels.enumerated() {
            let size = label.intrinsicContentSize
            label.frame = CGRect(x: index == 0 ? bounds.maxX - size.width - 3 : 3, y: faceInset + 1.5, width: size.width, height: size.height)
        }
        sendSubviewToBack(face)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -3, dy: 0).contains(point)
    }
}

/// The rows of keys. A touch on a letter key near its border may be handed to the neighbouring key.
/// Ряди клавіш. Дотик до літерної клавіші біля її межі може бути переданий сусідній клавіші.
private final class KeyRows: UIStackView {
    var retarget: ((_ key: UIButton, _ pointInRow: CGPoint) -> UIButton?)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard let key = hit as? TypingKey, let row = key.superview,
              let better = retarget?(key, convert(point, to: row)) else { return hit }
        return better
    }
}

extension UITextDocumentProxy {
    /// `documentIdentifier` is declared non-optional, but the host can hand over a proxy without
    /// one while a keyboard is still appearing; reading it directly then traps in the bridge
    /// (crash report of 2026-11-26, build 56). Read it through the Objective-C runtime instead.
    /// `documentIdentifier` оголошено неопціональним, але застосунок може передати проксі без нього,
    /// поки клавіатура ще з'являється; пряме читання тоді аварійно завершує процес на мосту
    /// (звіт про збій від 26.11.2026, збірка 56). Тому читаємо через середовище Objective-C.
    var documentID: UUID? {
        let key = "documentIdentifier"
        guard let object = self as? NSObject, object.responds(to: NSSelectorFromString(key)) else { return nil }
        return object.value(forKey: key) as? UUID
    }
}

/// A prediction slot whose title sits at a fixed height in the strip, like the system keyboard's.
/// Комірка підказки, текст якої стоїть на сталій висоті смуги, як у системній клавіатурі.
private final class SuggestionKey: UIButton {
    var titleCenter: CGFloat? { didSet { setNeedsLayout() } }

    override func titleRect(forContentRect contentRect: CGRect) -> CGRect {
        var rect = super.titleRect(forContentRect: contentRect)
        if let titleCenter { rect.origin.y = titleCenter - rect.height / 2 }
        // Keep a little air next to the dividers; a long word shrinks instead of touching them.
        // Лишаємо трохи повітря біля роздільників; довге слово зменшується, а не торкається їх.
        let widest = contentRect.width - 10
        if rect.width > widest {
            rect.origin.x = contentRect.minX + 5
            rect.size.width = max(0, widest)
        }
        return rect
    }
}

/// Animated bars shown in the strip while dictation records. The keyboard has no microphone
/// access, so the motion signals "recording" and does not follow the actual input level.
/// Анімовані смужки в смузі під час запису диктування. Клавіатура не має доступу до мікрофона,
/// тож рух означає «йде запис» і не повторює справжній рівень звуку.
private final class DictationWave: UIView {
    var centerLine: CGFloat? { didSet { setNeedsLayout() } }
    var isActive = false {
        didSet { if isActive != oldValue { animate() } }
    }
    private var bars: [CALayer] = []
    private var builtWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        let count = max(0, Int((bounds.width - 16) / 6))
        if builtWidth != bounds.width || bars.count != count {
            builtWidth = bounds.width
            bars.forEach { $0.removeFromSuperlayer() }
            bars = (0..<count).map { _ in
                let bar = CALayer()
                bar.cornerRadius = 1.5
                layer.addSublayer(bar)
                return bar
            }
        }
        let middle = centerLine ?? bounds.midY
        let left = (bounds.width - CGFloat(count) * 6 + 3) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = UIColor.label.withAlphaComponent(0.72).cgColor
            bar.bounds = CGRect(x: 0, y: 0, width: 3, height: 16)
            bar.position = CGPoint(x: left + CGFloat(index) * 6 + 1.5, y: middle)
        }
        CATransaction.commit()
        animate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        animate()
    }

    private func animate() {
        for (index, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            // A fixed, uneven pattern: neighbouring bars differ in height and tempo.
            // Сталий нерівний малюнок: сусідні смужки різняться висотою й темпом.
            let low = 0.18 + 0.12 * Double((index * 7) % 5) / 4
            let high = 0.55 + 0.45 * Double((index * 11) % 7) / 6
            guard isActive, window != nil, !UIAccessibility.isReduceMotionEnabled else {
                bar.transform = CATransform3DMakeScale(1, isActive ? (low + high) / 2 : low, 1)
                continue
            }
            let pulse = CABasicAnimation(keyPath: "transform.scale.y")
            pulse.fromValue = low
            pulse.toValue = high
            pulse.duration = 0.28 + 0.07 * Double((index * 5) % 6)
            pulse.timeOffset = 0.05 * Double((index * 3) % 8)
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            // Smooth enough for thin bars; without it a 120 Hz screen redraws them at full rate.
            // Досить плавно для тонких смужок; інакше екран 120 Гц перемальовує їх на повній частоті.
            pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pulse.isRemovedOnCompletion = false
            bar.add(pulse, forKey: "pulse")
        }
    }
}

final class KeyboardController: UIInputViewController {
    // Measured against the system keyboard on the same iPhone screen: rows repeat every 54 pt and sit
    // flush with the view's bottom edge; the strip above them is 50 pt.
    //
    // Known iOS 26/27 defect (Apple Developer Forums thread 843093, FB24460699): after a switch from
    // Apple's letter keyboard, or after leaving and re-entering the host app with the keyboard up, the
    // host adds a 17 pt inset above every third-party keyboard. The extension's view, window and safe
    // area stay identical, so the inset can be neither removed nor detected from here, and nothing may
    // be drawn into it. The strip's content therefore sits 3 pt above the strip's own middle: that is
    // 3 pt high without the inset and 3 pt low with it, instead of 6 pt off in one of the two states.
    //
    // Заміряно відносно системної клавіатури на тому самому екрані iPhone: крок рядів 54 pt, нижній
    // ряд — впритул до низу view; смуга над рядами — 50 pt.
    //
    // Відомий дефект iOS 26/27 (Apple Developer Forums, тема 843093, FB24460699): після перемикання з
    // літерної клавіатури Apple або після виходу із застосунку й повернення з відкритою клавіатурою
    // система додає над будь-якою сторонньою клавіатурою відступ 17 pt. View, вікно й безпечна зона
    // розширення лишаються тими самими, тож відступ не можна ні прибрати, ні виявити, і малювати в ньому
    // не можна. Тому вміст смуги стоїть на 3 pt вище її власної середини: без відступу це на 3 pt
    // зависоко, з відступом — на 3 pt занизько, а не на 6 pt мимо в одному з двох станів.
    private enum PortraitMetrics {
        static let height: CGFloat = 255
        static let top: CGFloat = 50
        static let gap: CGFloat = 11
        static let stripCenter: CGFloat = 19.5
    }

    private enum Strip {
        static let font = UIFont.systemFont(ofSize: 21, weight: .regular)
        static let text = UIColor.label.withAlphaComponent(0.72)
        static let micWidth: CGFloat = 40
        /// The microphone and «Actions» stand here on every page; undo and redo at the other end.
        /// Мікрофон і «Дії» стоять тут на кожній сторінці; «назад» і «вперед» — з іншого краю.
        static let actionsWidth: CGFloat = 38
        static let toolWidth: CGFloat = 40
    }

    private enum LandscapeMetrics {
        static let height: CGFloat = 229
        static let top: CGFloat = 27
        static let gap: CGFloat = 6
    }

    private enum Palette {
        static let key = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 0.27, alpha: 1) : .white
        }
        static let modifier = UIColor { traits in
            UIColor(white: traits.userInterfaceStyle == .dark ? 0.21 : 0.84, alpha: 1)
        }
        static let keyPreview = UIColor { traits in
            UIColor(white: traits.userInterfaceStyle == .dark ? 0.32 : 0.96, alpha: 1)
        }
        static let accent = UIColor(red: 0.18, green: 0.42, blue: 0.72, alpha: 1)
        static let caption = UIColor.secondaryLabel
        static let micIdle = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.40, green: 0.66, blue: 0.98, alpha: 1) : accent
        }
    }

    private struct Field: Equatable {
        let document: UUID?
        let before: String?
        let after: String?
        let selection: String?

        init(_ proxy: UITextDocumentProxy) {
            document = proxy.documentID
            before = proxy.documentContextBeforeInput
            after = proxy.documentContextAfterInput
            selection = proxy.selectedText
        }
    }

    private struct Request {
        enum State: Equatable { case starting, recording, finishing }
        let session: UUID
        let id: UUID
        let field: Field
        var state = State.starting
        var expires = Date().addingTimeInterval(4)
        /// The request fixes the whole text of the field instead of dictating into it.
        /// Запит виправляє весь текст поля, а не диктує в нього.
        var fixesText = false
        /// The keyboard records and sends this dictation itself; the app takes no part.
        /// Клавіатура записує й надсилає це диктування сама, без участі застосунку.
        var inPlace = false
        /// The selected text in full, when iOS shows only a part of it. / Виділене повністю, коли iOS показує лише частину.
        var full: String?
        /// What a voice command is applied to. / До чого застосовується голосова команда.
        var target: String? { full ?? field.selection.flatMap { $0.isEmpty ? nil : $0 } }

        var changedMessage: String {
            fixesText || target != nil ? String(localized: "The text changed meanwhile, so it was left as it is.")
                : String(localized: "The text field changed. The dictation will be in Actions ⊞ → Dictation history.")
        }
    }

    private struct WakeRequest {
        let id = UUID()
        let field: Field
        let layout: KeyboardLayout
        let expires: Date
    }

    private struct SuggestionContext: Equatable {
        let field: Field
        let layout: KeyboardLayout
        let word: KeyboardWord
    }

    private struct Suggestions: Equatable {
        let context: SuggestionContext
        let choices: [String]
        /// The first choice fixes the word before the space; this is that word as typed.
        /// Перший варіант виправляє слово перед пробілом; це воно, як його набрано.
        var finishedWord: String?
        /// Every choice takes the place of that word: the other readings of a swipe.
        /// Кожен варіант стає на місце того слова: інші прочитання свайпу.
        var replacesFinished = false
    }

    private struct CheckerResult: Equatable {
        let misspelled: Bool
        let words: [String]
    }

    private struct Trackpad {
        let document: UUID?
        var anchor: CGPoint
    }

    private struct DictationButtonState: Equatable {
        let request: Request.State?
        let hasSession: Bool
        let local: Bool
    }

    private var spaceShortcut = KeyboardSpaceShortcut()
    private static var wakeRequest: WakeRequest?

    private enum KeyPage { case letters, numbers, extended, emoji, clipboard, settings, actions }

    /// A word just written by a swipe: its other readings are offered in the strip, a backspace removes all of
    /// it, and the next letter starts a new word.
    /// Слово, щойно написане свайпом: інші прочитання пропонує смуга, стирання прибирає його цілком, а
    /// наступна літера починає нове слово.
    private struct Glided { let word: String; let options: [String]; let spaced: Bool }
    private var glided: Glided?
    private var glidePoints: [CGPoint] = []
    private var glideTask: Task<Void, Never>?
    private let glideTrail = CAShapeLayer()
    private var options = KeyboardOptions()
    private var held: (view: KeyboardHeldKeys, document: UUID?)?
    private var panel: UIView?
    private lazy var voice: KeyboardVoice = {
        let voice = KeyboardVoice()
        voice.onEvent = { [weak self] in self?.voiceChanged($0) }
        return voice
    }()
    /// After the microphone failed to start here, use the app for a while instead of waiting each time.
    /// Після невдалого запуску мікрофона тут якийсь час користуємося застосунком, а не чекаємо щоразу.
    private static var inPlaceRetryAfter = Date.distantPast
    private static let clipboardCountKey = "keyboard.clipboard-count"
    private var clipboardRead: Task<Void, Never>?

    private let dictationButton = UIButton(configuration: .plain())
    private let dictationWave = DictationWave()
    private let micDivider = UIView()
    /// Opens the page of named actions; on every page in the same place (owner, 2026-12-31: the controls were
    /// scattered over two pages and had no names).
    /// Відкриває сторінку дій із назвами; на кожній сторінці на тому самому місці.
    private let actionsButton = UIButton(type: .system)
    private var actionsShown: Bool?
    private var suggestionTrailing: NSLayoutConstraint?
    /// Undo and redo at the strip's trailing corner. / «Назад» і «вперед» у правому куті смуги.
    private let stripTools = UIStackView()
    private let undoButton = UIButton(type: .system)
    private let redoButton = UIButton(type: .system)
    /// A long selection as the user copied it, with what iOS shows of it and the clipboard's count.
    /// Довге виділення, як його скопіював користувач, разом із тим, що з нього показує iOS, і лічильником буфера.
    private var copied: (shown: String, text: String, count: Int)?
    private var copyTask: Task<Void, Never>?
    /// The clipboard's count after the last change made here. / Лічильник буфера після останньої зміни тут.
    private var countBeforeEdit: Int?
    private var countPending = false
    /// The text before the caret that the last deletion started from and left behind. The field answers late:
    /// counting the next deletion from its stale answer recorded the wrong letters, and undo then put back
    /// garbled text (measured with a 50 ms delay, 2026-12-31).
    /// Текст перед курсором, з якого почалося останнє стирання, і той, що мав лишитися. Поле відповідає із
    /// запізненням: лічба від старої відповіді записувала не ті літери, і «назад» повертало зіпсований текст.
    private var erased: (from: String, to: String, at: ContinuousClock.Instant)?
    private var history = KeyboardHistory()
    private var historyDocument: UUID?
    private var recordsHistory = true
    /// A word is being typed: the strip's tools give their width to suggestions. With two tools on a
    /// 393-point phone the wanted word dropped out of the strip up to 5 points more often (2026-12-30).
    /// Набирають слово: кнопки смуги віддають свою ширину підказкам. З двома кнопками потрібне слово
    /// випадало зі смуги до 5 п. частіше.
    private var composing = false
    /// The word the user brought back after an automatic fix; the next space must not fix it again.
    /// Слово, яке користувач повернув після автозаміни; наступний пробіл не має замінити його знову.
    private var rejectedFix: String?
    /// The end of the text when its last space was added by the keyboard, not typed: a mark goes back over
    /// it, and a space typed out of habit does not double it.
    /// Кінець тексту, коли останній пробіл додала клавіатура: знак стає перед ним, а пробіл, натиснутий за
    /// звичкою, його не подвоює.
    private var automaticSpace: String?
    /// A comma after a digit: 1,5 or «у 2025, коли». The next letter tells. / Кома після цифри: наступна літера покаже.
    private var commaAfterDigit = false
    private let localBadge = UIView()
    private var stripCenter: CGFloat? = PortraitMetrics.stripCenter
    private let statusLabel = UILabel()
    private let keyPreview = UILabel()
    private let suggestionBar = UIStackView()
    private let pinyinBar = KeyboardPinyinBar()
    private let keys = KeyRows()
    /// What the dictionary expects after the letters typed so far; nil between a change and the next refresh.
    /// Чого словник очікує після вже набраних літер; nil між зміною та наступним оновленням.
    private var letterWeights: [Character: Int]?
    private let globe = UIButton(configuration: .filled())
    private weak var spaceKey: UIButton?
    private weak var spaceCodeLabel: UILabel?
    private weak var spaceLanguageLabel: UILabel?
    private var spaceLanguageTask: Task<Void, Never>?
    private var spaceLanguageUntil: ContinuousClock.Instant?
    private var keyboardHeight: NSLayoutConstraint?
    private var rowsHeightConstraint: NSLayoutConstraint?
    private var stripHeight = PortraitMetrics.top
    private var dividerCenters: [NSLayoutConstraint] = []
    private var bottomInset: NSLayoutConstraint?
    private var suggestionBottom: NSLayoutConstraint?
    private var rowPadding = PortraitMetrics.gap / 2
    private var shiftButton: UIButton?
    private var letterButtons: [(UIButton, KeyboardLayout.Key)] = []
    private var feedback: UIImpactFeedbackGenerator?
    private var typingEngine: CHHapticEngine?
    private var typingPulse: CHHapticPatternPlayer?
    private var typingPulseRetryAfter = ContinuousClock.now
    private lazy var checker = UITextChecker()
    private let lexicon = KeyboardCompletionLexicon()
    private let pinyinLexicon = KeyboardPinyinLexicon()
    private var supplementaryRequested = false
    private lazy var dictionaries = UITextChecker.availableLanguages
    private var suggestionDividers: [UIView] = []
    private var suggestions: Suggestions?
    private var suggestionRefresh: Task<Void, Never>?
    private var correctionRefresh: Task<Void, Never>?
    private var suggestionGeneration = 0
    private var checkerCache: [String: CheckerResult] = [:]
    private var pressedSuggestion: (index: Int, options: Suggestions)?
    private var pinyin = KeyboardPinyinComposition()
    private var pinyinField: Field?
    private var pinyinCandidates: [String] = []
    private var pinyinRefresh: Task<Void, Never>?
    private var touchedKeys: Set<ObjectIdentifier> = []
    private var lastEdit = ContinuousClock.now - .seconds(1)
    /// The end of the text before the caret right after the last letter key or backspace: while the field
    /// still ends like this, the word at the caret is being typed, not revisited.
    /// Кінець тексту перед курсором одразу після останньої літери чи стирання: поки поле закінчується так
    /// само, слово біля курсора набирають, а не повернулися до нього.
    private var composedText: String?
    /// The letter just typed, until the field is next read for suggestions: the snapshot above is taken
    /// from that read instead of a separate round trip to the host app on every key.
    /// Щойно набрана літера — до наступного читання поля для підказок: знімок вище береться з того
    /// читання, а не окремим запитом до застосунку на кожну клавішу.
    private var composedLetter: Character?
    /// Letters of the word being written were erased: the user is correcting it by hand.
    /// У слові, яке пишуть, стирали літери: користувач виправляє його власноруч.
    private var wordErased = false
    /// A fix sure enough to replace the word at the caret when it is finished, with the text before the
    /// caret it was computed for. It outlives a switch to the numbers page, where the strip is hidden.
    /// Виправлення, достатньо певне, щоб замінити слово біля курсора, коли його завершено, і текст перед
    /// курсором, для якого його пораховано. Переживає перехід на сторінку цифр, де смуги немає.
    private var sureFix: (before: String, typed: String, fix: String)?
    /// The last automatic replacement, so the next backspace brings the typed word back.
    /// Остання автоматична заміна: наступне стирання повертає набране слово.
    private var undoableFix: (typed: String, replaced: String, previous: String?)?
    private var correctsAutomatically = true
    /// Characters that finish a word and let a sure fix replace it (owner, 2026-12-30).
    /// Символи, що завершують слово й дозволяють певному виправленню його замінити.
    private static let correctingMarks: Set<String> = [" ", ",", ".", "!", "?", "-", ":"]
    /// When the idle keyboard next reads the dictation status from the shared keychain.
    /// Коли клавіатура в спокої наступного разу прочитає стан диктування зі спільного сховища.
    private var statusCheckAfter = ContinuousClock.now
    private var statusSignal: BridgeSignal?
    private var lastActivity = ContinuousClock.now
    private var sleepsLong = false
    /// Text before the caret and the selection at the last look: while they stay the same there is nothing to do.
    /// Текст перед курсором і виділення під час останнього погляду: доки вони ті самі, робити нічого.
    private var seenField: (before: String?, selection: String?)?
    /// The haptic engine draws power while it runs; it stops after this pause and starts with the next touch.
    /// Тактильний рушій споживає енергію, доки працює; після цієї паузи він зупиняється до наступного дотику.
    private static let hapticRest: Duration = .seconds(20)
    private var proxyCheckAfter = ContinuousClock.now
    private var proxyCheckInterval = Duration.milliseconds(160)
    private var deleteRepeat: Task<Void, Never>?
    private var deletedOnTouchDown = false
    private var heldLetters: [UIButton] = []
    private var committedEarly: Set<ObjectIdentifier> = []
    private weak var glideGesture: GlideGesture?
    private var trackpad: Trackpad?
    private var verticalCursorMove: Task<Void, Never>?
    private var renderedDictation: DictationButtonState?
    private weak var previewButton: UIButton?
    private weak var latestTouch: UIButton?
    private var previewStarted = ContinuousClock.now
    private var previewDismissal: Task<Void, Never>?
    private var status: DictationBridge.Status?
    private var pending: Request?
    private var pollTask: Task<Void, Never>?
    private var errorMessage: String?
    private var errorUntil = Date.distantPast
    private let layout = KeyboardLayout.extensionLayout(in: Bundle.main.infoDictionary)
    private var page = KeyPage.letters
    private var uppercase = false
    private var capitalization = KeyboardCapitalization.none
    private var manualShift = false
    private var caseRenderPending = false
    private var visible = false

    override func loadView() {
        let panel = UIInputView(frame: .zero, inputViewStyle: .keyboard)
        // iOS can skip transparent pixels when routing touches to the keyboard extension.
        // iOS може не передавати розширенню клавіатури дотики до прозорих пікселів.
        panel.backgroundColor = UIColor(white: 0.5, alpha: 0.01)
        panel.isOpaque = false
        view = panel
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureView()
        keys.retarget = { [weak self] key, point in self?.neighbour(of: key, at: point) }
        let glide = GlideGesture(target: self, action: #selector(glideMoved(_:)))
        glide.maximumNumberOfTouches = 1
        glide.delegate = self
        keys.addGestureRecognizer(glide)
        glideGesture = glide
        glideTrail.fillColor = nil
        glideTrail.strokeColor = Palette.accent.withAlphaComponent(0.55).cgColor
        glideTrail.lineWidth = 5
        glideTrail.lineCap = .round
        glideTrail.lineJoin = .round
        view.layer.addSublayer(glideTrail)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        visible = true
        proxyCheckInterval = .milliseconds(160)
        proxyCheckAfter = .now
        spaceLanguageUntil = nil
        primaryLanguage = layout.speechLocale
        supplementaryRequested = false
        correctsAutomatically = (try? DictationBridge.keyboardDictionarySettings())?.correctsAutomatically ?? true
        options = (try? DictationBridge.keyboardOptions()) ?? KeyboardOptions()
        closePanel()
        prepareVocabulary()
        manualShift = false
        refreshAutomaticCase()
        buildKeys()
        // A rigid pulse gives a crisp click; UIKit controls its envelope, not our own timer.
        // Чіткий імпульс дає різкий клац; його форму визначає UIKit, без власного таймера.
        if #available(iOS 17.5, *) {
            feedback = UIImpactFeedbackGenerator(style: .rigid, view: view)
        } else {
            feedback = UIImpactFeedbackGenerator(style: .rigid)
        }
        feedback?.prepare()
        prepareTypingPulse()
        lastActivity = .now
        seenField = nil
        statusCheckAfter = .now
        statusSignal = BridgeSignal(.status) { [weak self] in
            self?.statusCheckAfter = .now
            self?.startPolling()
        }
        startPolling()
    }

    private func startPolling() {
        guard visible else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.poll()
                guard let pause = self?.pollPause, !Task.isCancelled else { return }
                do { try await Task.sleep(for: pause, tolerance: pause / 4) } catch { return }
            }
        }
    }

    private var pollPause: Duration {
        let pause = KeyboardIdlePace.interval(sinceActivity: .now - lastActivity,
                                              awaitsApp: (pending != nil && pending?.inPlace != true) || Self.wakeRequest != nil,
                                              inPlace: pending != nil)
        sleepsLong = pause >= .milliseconds(500)
        return pause
    }

    /// The user is here again: look around often for a while.
    /// Користувач знову діє: якийсь час озираємося часто.
    private func noteActivity() {
        lastActivity = .now
        if sleepsLong {
            sleepsLong = false
            startPolling()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        spaceLanguageUntil = .now + .seconds(1)
        updateSpaceLanguage()
        // System edge gestures hold back touches near the screen edges; keys there must react at once.
        // Системні жести країв екрана притримують дотики біля країв; клавіші там мають реагувати одразу.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        KeyboardRecording.purgeExpired()
        if hasFullAccess { DictationBridge.purgeExpired() }
        if hasFullAccess, let grant = (try? DictationBridge.voiceGrant()) ?? nil { voice.recover(grant) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        visible = false
        spaceShortcut.reset()
        spaceLanguageUntil = nil
        spaceLanguageTask?.cancel()
        spaceLanguageLabel?.removeFromSuperview()
        clearPinyin()
        discardTypingEngine()
        feedback = nil
        pollTask?.cancel()
        pollTask = nil
        statusSignal = nil
        cancelPending()
        voice.discardUnsent()
        copied = nil
        copyTask?.cancel()
        copyTask = nil
        endHeldKey()
        glideTask?.cancel()
        glided = nil
        clipboardRead?.cancel()
        clearPreview()
        touchedKeys.removeAll()
        heldLetters.removeAll()
        committedEarly.removeAll()
        endDeleteRepeat()
        endTrackpad()
        verticalCursorMove?.cancel()
        cancelSuggestionRefresh()
        pressedSuggestion = nil
        displaySuggestions(nil)
        super.viewWillDisappear(animated)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        checkerCache.removeAll()
        Task { [lexicon, pinyinLexicon] in
            await lexicon.release()
            await pinyinLexicon.release()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        globe.isHidden = !needsInputModeSwitchKey
        let landscape = view.bounds.width > 480
        let padding = (landscape ? LandscapeMetrics.gap : PortraitMetrics.gap) / 2
        if rowPadding != padding {
            rowPadding = padding
            bottomInset?.constant = bottomInsetConstant(landscape: landscape)
            suggestionBottom?.constant = padding - 3
            for case let row as UIStackView in keys.arrangedSubviews {
                for case let key as UIButton in row.arrangedSubviews {
                    key.configuration?.background.backgroundInsets = keyBackgroundInsets
                    (key as? TypingKey)?.faceInset = padding
                }
            }
        }
        // Reserve the top strip even when there are no suggestions.
        // Резервуємо місце для верхньої смуги, навіть коли підказок немає.
        let height = landscape ? LandscapeMetrics.height : PortraitMetrics.height + numberRowHeight
        let rows = rowsHeight(landscape: landscape)
        if keyboardHeight?.constant != height { keyboardHeight?.constant = height }
        if rowsHeightConstraint?.constant != rows { rowsHeightConstraint?.constant = rows }
        let bottom = bottomInsetConstant(landscape: landscape)
        if bottomInset?.constant != bottom { bottomInset?.constant = bottom }
    }

    /// The rows keep their size and stay pinned to the bottom; the strip takes whatever height is left.
    /// Ряди зберігають розмір і притиснуті донизу; смуга забирає решту висоти.
    private func rowsHeight(landscape: Bool) -> CGFloat {
        landscape ? LandscapeMetrics.height - LandscapeMetrics.top + LandscapeMetrics.gap - 8
            : PortraitMetrics.height - PortraitMetrics.top + PortraitMetrics.gap + numberRowHeight
    }

    /// The extra row of digits above the letters; portrait only, where there is height for it. The keyboard
    /// keeps this height on every page so that it does not jump.
    /// Додатковий ряд цифр над літерами; лише у портреті, де вистачає висоти. Клавіатура тримає цю висоту на
    /// всіх сторінках, щоб не стрибати.
    private var numberRowHeight: CGFloat { options.numberRow && layout != .hindi ? 44 : 0 }
    private var showsNumberRow: Bool { numberRowHeight > 0 && page == .letters && view.bounds.width <= 480 }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Centre the strip's content in the strip's actual height, whatever height the system gave the view.
        // Центруємо вміст смуги за її фактичною висотою, яку б висоту система не дала view.
        let strip = keys.frame.minY + rowPadding
        placeLocalBadge()
        let center: CGFloat? = view.bounds.width > 480 ? nil
            : (strip * PortraitMetrics.stripCenter / PortraitMetrics.top * 2).rounded() / 2
        guard strip > 0, center != stripCenter || strip != stripHeight else { return }
        stripHeight = strip
        stripCenter = center
        placeLocalBadge()
        for case let slot as SuggestionKey in suggestionBar.arrangedSubviews { slot.titleCenter = center }
        dictationWave.centerLine = center
        for constraint in dividerCenters { constraint.constant = center ?? (strip - 3) / 2 }
        renderedDictation = nil
        renderState()
    }

    /// Runs on every layout pass: the button has no size when it is first rendered.
    /// Виконується на кожному проході розмітки: під час першого рендеру кнопка ще не має розміру.
    private func placeLocalBadge() {
        localBadge.frame = CGRect(x: dictationButton.bounds.midX + 7,
                                  y: (stripCenter ?? dictationButton.bounds.midY) - 13, width: 6, height: 6)
    }

    /// Portrait: the last row's key face ends at the view's bottom edge, like the system keyboard.
    /// Портрет: низ клавіш останнього ряду збігається з нижнім краєм view, як у системній клавіатурі.
    private func bottomInsetConstant(landscape: Bool) -> CGFloat {
        landscape ? rowPadding - 8 : rowPadding
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        noteActivity()
        // Hosts can send using their own button and clear the field without a Return event.
        // Застосунок може надіслати власною кнопкою й очистити поле без події Enter.
        if page != .letters, !textDocumentProxy.hasText { returnToLetters() }
        // A field emptied by someone else was sent: its text must not come back into the next message.
        // Поле, яке спорожнив хтось інший, надіслано: його текст не має повертатися в наступне повідомлення.
        if readCheck == nil, fieldTask == nil, history.canUndo || history.canRedo, !history.mayHaveEmptiedField, .now - lastEdit > .milliseconds(250),
           !textDocumentProxy.hasText {
            history.clear()
            updateSuggestionVisibility()
        }
        clearPinyinIfFieldChanged()
        if let pending, fieldTask == nil, pending.field != Field(textDocumentProxy) {
            cancelPending()
            showError(pending.inPlace ? pending.changedMessage
                : String(localized: "The text field changed. Your dictation is saved in Tacet."))
        }
        refreshCaseAfterExternalChange()
        scheduleSuggestions()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        noteActivity()
        clearPinyinIfFieldChanged()
        refreshCaseAfterExternalChange()
        scheduleSuggestions()
    }

    private func configureView() {
        keys.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keys)
        let height = view.heightAnchor.constraint(equalToConstant: PortraitMetrics.height)
        // Just below required, so it never conflicts with the transient height the system applies while the keyboard appears.
        // Трохи нижче обов'язкового, щоб не конфліктувати з тимчасовою висотою, яку система задає під час появи клавіатури.
        height.priority = UILayoutPriority(999)
        height.isActive = true
        keyboardHeight = height
        let rows = keys.heightAnchor.constraint(equalToConstant: rowsHeight(landscape: false))
        let bottom = keys.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: bottomInsetConstant(landscape: false))
        rowsHeightConstraint = rows
        bottomInset = bottom
        NSLayoutConstraint.activate([
            keys.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6.5),
            keys.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6.5),
            rows,
            bottom
        ])
        dictationButton.accessibilityIdentifier = "tacet-dictation"
        dictationButton.addTarget(self, action: #selector(dictationTapped), for: .touchUpInside)
        dictationButton.addTarget(self, action: #selector(keyFeedback), for: .touchDown)
        configureSuggestionBar()
        statusLabel.font = .preferredFont(forTextStyle: .caption1)
        statusLabel.textColor = Palette.caption
        statusLabel.textAlignment = .center
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.8
        statusLabel.accessibilityIdentifier = "tacet-dictation-status"
        statusLabel.isHidden = true
        statusLabel.numberOfLines = 2
        statusLabel.backgroundColor = .clear
        statusLabel.layer.cornerRadius = 9
        statusLabel.clipsToBounds = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: suggestionBar.topAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: suggestionBar.leadingAnchor, constant: 4),
            statusLabel.trailingAnchor.constraint(equalTo: keys.trailingAnchor, constant: -12),
            statusLabel.bottomAnchor.constraint(equalTo: suggestionBar.bottomAnchor)
        ])
        keyPreview.textAlignment = .center
        keyPreview.textColor = .label
        keyPreview.font = .systemFont(ofSize: 34, weight: .regular)
        keyPreview.backgroundColor = Palette.keyPreview
        keyPreview.layer.cornerRadius = 14
        keyPreview.clipsToBounds = true
        keyPreview.isAccessibilityElement = false
        keyPreview.isUserInteractionEnabled = false
        keyPreview.isHidden = true
        view.addSubview(keyPreview)
        keys.axis = .vertical
        keys.distribution = .fillEqually
        keys.spacing = 0
        globe.configuration?.image = UIImage(systemName: "globe")
        globe.configuration?.background.backgroundInsets = keyBackgroundInsets
        globe.configuration?.baseBackgroundColor = Palette.modifier
        globe.configuration?.baseForegroundColor = .label
        globe.accessibilityLabel = String(localized: "Switch keyboard")
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        globe.addTarget(self, action: #selector(keyFeedback), for: .touchDown)
        let globeWidth = globe.widthAnchor.constraint(equalToConstant: 40)
        globeWidth.priority = .defaultHigh
        globeWidth.isActive = true
        renderState()
    }

    private func configureSuggestionBar() {
        suggestionBar.translatesAutoresizingMaskIntoConstraints = false
        suggestionBar.distribution = .fillEqually
        suggestionBar.spacing = 0
        suggestionBar.isHidden = true
        view.addSubview(suggestionBar)
        // Dictation lives at the strip's leading corner, where the system keyboard keeps its own control.
        // Диктування стоїть у лівому куті смуги, де системна клавіатура тримає власний елемент.
        dictationButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dictationButton)
        micDivider.isUserInteractionEnabled = false
        micDivider.isHidden = true
        micDivider.backgroundColor = Palette.caption.withAlphaComponent(0.22)
        micDivider.translatesAutoresizingMaskIntoConstraints = false
        actionsButton.addSubview(micDivider)
        dictationWave.isUserInteractionEnabled = false
        dictationWave.isHidden = true
        dictationWave.isAccessibilityElement = false
        dictationWave.centerLine = stripCenter
        dictationWave.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dictationWave)
        let bottom = suggestionBar.bottomAnchor.constraint(equalTo: keys.topAnchor, constant: rowPadding - 3)
        let micCenter = micDivider.centerYAnchor.constraint(equalTo: actionsButton.centerYAnchor)
        suggestionBottom = bottom
        NSLayoutConstraint.activate([
            suggestionBar.topAnchor.constraint(equalTo: view.topAnchor),
            bottom,
            suggestionBar.leadingAnchor.constraint(equalTo: dictationButton.trailingAnchor, constant: Strip.actionsWidth),
            dictationButton.leadingAnchor.constraint(equalTo: keys.leadingAnchor),
            dictationButton.topAnchor.constraint(equalTo: view.topAnchor),
            dictationButton.bottomAnchor.constraint(equalTo: suggestionBar.bottomAnchor),
            dictationButton.widthAnchor.constraint(equalToConstant: Strip.micWidth),
            micDivider.trailingAnchor.constraint(equalTo: actionsButton.trailingAnchor),
            micCenter,
            micDivider.heightAnchor.constraint(equalToConstant: 22),
            micDivider.widthAnchor.constraint(equalToConstant: 1),
            dictationWave.topAnchor.constraint(equalTo: suggestionBar.topAnchor),
            dictationWave.bottomAnchor.constraint(equalTo: suggestionBar.bottomAnchor),
            dictationWave.leadingAnchor.constraint(equalTo: suggestionBar.leadingAnchor),
            dictationWave.trailingAnchor.constraint(equalTo: suggestionBar.trailingAnchor),
        ])
        let trailing = suggestionBar.trailingAnchor.constraint(equalTo: keys.trailingAnchor)
        suggestionTrailing = trailing
        actionsButton.tintColor = Palette.micIdle
        actionsButton.accessibilityLabel = String(localized: "Actions")
        actionsButton.accessibilityIdentifier = "tacet-actions"
        actionsButton.translatesAutoresizingMaskIntoConstraints = false
        actionsButton.addTarget(self, action: #selector(keyFeedback), for: .touchDown)
        actionsButton.addAction(UIAction { [weak self] _ in self?.actionsTapped() }, for: .primaryActionTriggered)
        view.addSubview(actionsButton)
        for (button, symbol, label, identifier, back) in [
            (undoButton, "arrow.uturn.backward", String(localized: "Undo"), "tacet-undo", true),
            (redoButton, "arrow.uturn.forward", String(localized: "Redo"), "tacet-redo", false),
        ] {
            button.setImage(UIImage(systemName: symbol,
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
            button.tintColor = Palette.micIdle
            button.isHidden = true
            button.accessibilityLabel = label
            button.accessibilityIdentifier = identifier
            button.addTarget(self, action: #selector(keyFeedback), for: .touchDown)
            button.addAction(UIAction { [weak self] _ in self?.stepThroughHistory(back: back) }, for: .primaryActionTriggered)
        }
        stripTools.translatesAutoresizingMaskIntoConstraints = false
        for button in [undoButton, redoButton] {
            stripTools.addArrangedSubview(button)
            let width = button.widthAnchor.constraint(equalToConstant: Strip.toolWidth)
            width.priority = .init(999)
            width.isActive = true
        }
        view.addSubview(stripTools)
        let fixCenter = stripTools.centerYAnchor.constraint(equalTo: view.topAnchor, constant: PortraitMetrics.stripCenter)
        dividerCenters.append(fixCenter)
        NSLayoutConstraint.activate([
            trailing,
            stripTools.trailingAnchor.constraint(equalTo: keys.trailingAnchor),
            stripTools.heightAnchor.constraint(equalToConstant: 40),
            actionsButton.leadingAnchor.constraint(equalTo: dictationButton.trailingAnchor),
            actionsButton.widthAnchor.constraint(equalToConstant: Strip.actionsWidth),
            actionsButton.centerYAnchor.constraint(equalTo: stripTools.centerYAnchor),
            actionsButton.heightAnchor.constraint(equalToConstant: 40),
            fixCenter,
        ])
        for index in 0..<3 {
            // A custom button: system buttons cross-fade every title change, which reads as lag in a
            // strip that updates on each key.
            // Кнопка типу custom: системні плавно змінюють кожен заголовок, і в смузі, що оновлюється
            // з кожною клавішею, це виглядає як затримка.
            let button = SuggestionKey(type: .custom)
            button.setTitleColor(Strip.text.withAlphaComponent(0.35), for: .highlighted)
            button.titleCenter = stripCenter
            button.setTitleColor(Strip.text, for: .normal)
            button.titleLabel?.font = Strip.font
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.6
            button.titleLabel?.lineBreakMode = .byClipping
            button.accessibilityIdentifier = "tacet-suggestion-\(index)"
            button.accessibilityHint = String(localized: "Replaces the word you are typing.")
            button.tag = index
            button.isEnabled = false
            button.isAccessibilityElement = false
            button.addTarget(self, action: #selector(suggestionTouched(_:)), for: .touchDown)
            button.addTarget(self, action: #selector(suggestionTouchCancelled(_:)), for: [.touchUpOutside, .touchCancel])
            button.addAction(UIAction { [weak self] _ in self?.applySuggestion(at: index) }, for: .primaryActionTriggered)
            suggestionBar.addArrangedSubview(button)
            let divider = UIView()
            divider.isUserInteractionEnabled = false
            divider.isHidden = true
            divider.backgroundColor = Palette.caption.withAlphaComponent(0.22)
            divider.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(divider)
            let center = divider.centerYAnchor.constraint(equalTo: button.topAnchor, constant: PortraitMetrics.stripCenter)
            dividerCenters.append(center)
            NSLayoutConstraint.activate([
                divider.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                center,
                divider.heightAnchor.constraint(equalToConstant: 22),
                divider.widthAnchor.constraint(equalToConstant: 1),
            ])
            suggestionDividers.append(divider)
        }
        pinyinBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pinyinBar)
        NSLayoutConstraint.activate([
            pinyinBar.topAnchor.constraint(equalTo: suggestionBar.topAnchor),
            pinyinBar.bottomAnchor.constraint(equalTo: suggestionBar.bottomAnchor),
            pinyinBar.leadingAnchor.constraint(equalTo: suggestionBar.leadingAnchor),
            pinyinBar.trailingAnchor.constraint(equalTo: suggestionBar.trailingAnchor),
        ])
        pinyinBar.onTouch = { [weak self] in self?.keyFeedback() }
        pinyinBar.onChoice = { [weak self] choice in
            guard let self, choice.composition == pinyin.text else { return }
            commitPinyin(choice: choice.candidate)
        }
    }

    /// Pause after the last change before the strip is recomputed: long enough to merge the host's echo of
    /// our own edit with the edit itself, short enough to feel immediate (was 35 ms until 2026-12-30).
    /// Пауза після останньої зміни перед перерахунком смуги: достатня, щоб злити відлуння власної правки
    /// із самою правкою, і коротка, щоб відчуватися миттєвою (до 30.12.2026 було 35 мс).
    static let suggestionDelay: Duration = .milliseconds(20)

    /// The neighbouring letter key a touch near the border more likely meant, if any.
    /// Сусідня літерна клавіша, яку дотик біля межі ймовірніше мав на увазі, якщо така є.
    private func neighbour(of key: UIButton, at point: CGPoint) -> UIButton? {
        guard let weights = letterWeights, page == .letters, trackpad == nil,
              let row = key.superview as? UIStackView,
              let place = row.arrangedSubviews.firstIndex(of: key) else { return nil }
        let pitch = key.frame.width + row.spacing
        guard pitch > 0 else { return nil }
        let offset = (point.x - key.frame.midX) / pitch
        let other = place + (offset > 0 ? 1 : -1)
        guard row.arrangedSubviews.indices.contains(other),
              let candidate = row.arrangedSubviews[other] as? TypingKey, !candidate.isHidden else { return nil }
        func weight(_ button: UIButton) -> Int? {
            letterButtons.first { $0.0 === button }?.1.text.lowercased().first.flatMap { weights[$0] }
        }
        return KeyboardTouchModel.prefersNeighbour(offset: abs(Double(offset)), keyWeight: weight(key),
                                                   neighbourWeight: weight(candidate)) ? candidate : nil
    }

    private func scheduleSuggestions() {
        letterWeights = nil
        guard canShowSuggestions else {
            cancelSuggestionRefresh()
            if suggestions != nil { displaySuggestions(nil) }
            return
        }
        suggestionGeneration &+= 1
        correctionRefresh?.cancel()
        correctionRefresh = nil
        guard suggestionRefresh == nil else { return }
        suggestionRefresh = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: Self.suggestionDelay) } catch { return }
                guard let self else { break }
                let generation = suggestionGeneration
                await refreshSuggestions(generation: generation)
                guard !Task.isCancelled else { return }
                if generation != suggestionGeneration { continue }
                suggestionRefresh = nil
                return
            }
        }
    }

    private func cancelSuggestionRefresh() {
        suggestionRefresh?.cancel()
        suggestionRefresh = nil
        correctionRefresh?.cancel()
        correctionRefresh = nil
    }

    private var canShowSuggestions: Bool {
        visible && page == .letters && !layout.usesPinyin && pending == nil && trackpad == nil
            && deleteRepeat == nil
    }

    private func prepareVocabulary() {
        let activeLayout = layout
        if activeLayout.usesPinyin {
            Task { [lexicon] in await lexicon.release() }
            Task(priority: .utility) { [pinyinLexicon] in await pinyinLexicon.prepare() }
        } else {
            Task { [pinyinLexicon] in await pinyinLexicon.release() }
            let companions = options.mixesLanguages
                ? KeyboardOptions.companions(of: activeLayout, among: (try? DictationBridge.keyboardLayouts()) ?? []) : []
            Task(priority: .utility) { [lexicon] in
                await lexicon.setCompanions(companions)
                await lexicon.prepare(activeLayout)
            }
        }
        if !supplementaryRequested {
            supplementaryRequested = true
            requestSupplementaryLexicon { [weak self] system in
                let entries = system.entries.prefix(2_000).map {
                    KeyboardCompletionLexicon.Supplement(input: $0.userInput, output: $0.documentText)
                }
                guard let self else { return }
                Task { [lexicon] in await lexicon.setSupplementary(entries) }
            }
        }
    }

    private func suggestionContext(in proxy: UITextDocumentProxy) -> SuggestionContext? {
        guard proxy.autocorrectionType != .no, proxy.spellCheckingType != .no, proxy.isSecureTextEntry != true else {
            return nil
        }
        switch proxy.keyboardType {
        case .URL, .emailAddress, .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad:
            return nil
        default:
            let field = Field(proxy)
            if let letter = composedLetter, let before = field.before, before.last == letter {
                composedText = String(before.suffix(48))
                composedLetter = nil
            }
            let typing = composedLetter != nil || composedText.map { field.before?.hasSuffix($0) == true } ?? false
            if composing, !typing {
                composing = false
                updateSuggestionVisibility()
            }
            guard let word = KeyboardWord(before: field.before, after: field.after, selection: field.selection,
                                          typing: typing) else { return nil }
            return SuggestionContext(field: field, layout: layout, word: word)
        }
    }

    private func refreshSuggestions(generation: Int) async {
        guard canShowSuggestions, let context = suggestionContext(in: textDocumentProxy) else {
            displaySuggestions(nil)
            return
        }
        // The host echoes every edit back (textDidChange, selectionDidChange), so most refreshes find the
        // field exactly as the strip already shows it: nothing to compute or redraw.
        // Застосунок повертає кожну правку відлунням, тож більшість оновлень застає поле таким, яким його
        // вже показує смуга: рахувати й перемальовувати нічого.
        // Before anything else: the next touch may come before the strip is ready.
        // Перш за все: наступний дотик може прийти раніше, ніж буде готова смуга.
        if letterWeights == nil, context.word.canComplete, context.word.addsSpace || context.word.typing,
           !context.word.text.isEmpty, context.layout != .hindi {
            let weights = await lexicon.nextLetters(after: context.word.completionPrefix, layout: context.layout)
            guard !Task.isCancelled, generation == suggestionGeneration else { return }
            letterWeights = weights.isEmpty ? nil : weights
        }
        if let suggestions, suggestions.context == context { return }
        // The other readings of a swipe stay at hand, also past the space that follows the word.
        // Інші прочитання свайпу лишаються під рукою, і після пробілу за словом.
        if let glided, context.word.text == (glided.spaced ? "" : glided.word),
           !glided.spaced || context.field.before?.hasSuffix(glided.word + " ") == true {
            displaySuggestions(Suggestions(context: context, choices: fitToStrip([glided.word] + glided.options, word: context.word),
                                           finishedWord: glided.spaced ? glided.word : nil, replacesFinished: glided.spaced))
            return
        }
        let match = await lexicon.match(for: context.word, layout: context.layout)
        // A change made while the engine worked raises the generation; the field is not read a second time.
        // Зміна під час роботи рушія підвищує покоління; поле вдруге не читається.
        guard !Task.isCancelled, generation == suggestionGeneration, canShowSuggestions else { return }
        if let fix = match.autocorrection(for: context.word), let before = context.field.before {
            sureFix = (before, context.word.text, fix)
        }
        // Like the system keyboard, always offer the word at the caret, then refine the alternatives in place.
        // Як системна клавіатура, завжди показуємо слово біля курсора й уточнюємо варіанти на місці.
        let key = "\(context.layout.rawValue)|\(context.word.canComplete)|\(context.word.text)|\(context.word.previous ?? "")"
        let cached = checkerCache[key]
        displaySuggestions(suggestions(for: context, match: match, checker: cached))
        guard !match.indexed, !match.known, cached == nil, context.word.text.count >= 2,
              match.completions.count + match.corrections.count < 2 else { return }

        // UIKit is a fallback only when the bundled index is unavailable; its calls block the main actor.
        // UIKit — запасний варіант лише без власного індексу, бо його виклики блокують головний потік.
        correctionRefresh?.cancel()
        correctionRefresh = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(200))
                while self?.touchedKeys.isEmpty == false { try await Task.sleep(for: .milliseconds(50)) }
            } catch { return }
            guard let self, generation == suggestionGeneration, canShowSuggestions,
                  suggestionContext(in: textDocumentProxy) == context else { return }
            let result = checkerResult(for: context.word, layout: context.layout, known: match.known)
            if checkerCache.count >= 256 { checkerCache.removeAll() }
            checkerCache[key] = result
            displaySuggestions(suggestions(for: context, match: match, checker: result))
        }
    }

    private func suggestions(for context: SuggestionContext, match: KeyboardCompletionLexicon.Match,
                             checker: CheckerResult?) -> Suggestions {
        let choices = match.choices(for: context.word, checkerWords: checker?.words ?? [],
                                    checkerMisspelled: checker?.misspelled == true)
        let fitted = fitToStrip(choices, word: context.word)
        let fixesFinished = context.word.text.isEmpty && match.finishedFix != nil && fitted.first == match.finishedFix
        return Suggestions(context: context, choices: fitted, finishedWord: fixesFinished ? match.finishedWord : nil)
    }

    /// A long word does not fit one of three slots without shrinking its font, so the strip then shows
    /// the two best suggestions in wider slots. Measured at the strip font, the first slot with the
    /// quotes it carries around the typed word.
    /// Довге слово не вміщується в одне з трьох місць без зменшення шрифту, тож смуга показує дві
    /// найкращі підказки в ширших місцях. Міряємо шрифтом смуги; перше місце — з лапками навколо набраного.
    private func fitToStrip(_ choices: [String], word: KeyboardWord) -> [String] {
        // The width the strip is about to have: its tools may have just come or gone, before layout.
        // Ширина, яку смуга зараз отримає: кнопки могли щойно з'явитися чи зникнути, ще до розкладки.
        let whole = keys.bounds.width > 0 ? keys.bounds.width : view.bounds.width
        let strip = whole - Strip.micWidth - Strip.actionsWidth + (suggestionTrailing?.constant ?? 0)
        let literal = !word.text.isEmpty && choices.first == word.text
        // The slot title keeps 5 pt of air on each side (SuggestionKey.titleRect).
        // Назва в місці лишає по 5 пунктів повітря з кожного боку (SuggestionKey.titleRect).
        return KeyboardStripFit.choices(choices, slotWidth: strip / 3 - 10) { index, title in
            let shown = index == 0 && literal ? "“" + title + "”" : title
            return (shown as NSString).size(withAttributes: [.font: Strip.font]).width
        }
    }

    private func checkerResult(for word: KeyboardWord, layout: KeyboardLayout, known: Bool) -> CheckerResult {
        guard let language = KeyboardWord.dictionary(for: layout, in: dictionaries) else {
            return CheckerResult(misspelled: false, words: [])
        }
        let range = NSRange(location: 0, length: word.text.utf16.count)
        let misspelled = !known && checker.rangeOfMisspelledWord(in: word.text, range: range, startingAt: 0,
                                                                 wrap: false, language: language) == range
        let completions = word.completions(checker.completions(forPartialWordRange: range, in: word.text,
                                                               language: language) ?? [])
        // Some dictionaries (Ukrainian) never flag a word but still return guesses, so an unknown
        // word with no continuation is treated as a possible typo too.
        // Деякі словники (український) ніколи не позначають слово помилковим, але повертають
        // варіанти, тож невідоме слово без продовжень теж вважаємо можливою помилкою.
        guard misspelled || (!known && completions.isEmpty) else { return CheckerResult(misspelled: false, words: completions) }
        let corrections = word.corrections(checker.guesses(forWordRange: range, in: word.text, language: language) ?? [])
        // An unfinished word at the caret is most likely still being typed; elsewhere it is a typo.
        // Незавершене слово біля курсора, найімовірніше, ще набирається; деінде це помилка.
        return CheckerResult(misspelled: misspelled || !corrections.isEmpty,
                             words: word.canComplete ? completions + corrections : corrections + completions)
    }

    private func displaySuggestions(_ options: Suggestions?) {
        guard suggestions != options else { return }
        suggestions = options
        let choices = options?.choices ?? []
        let locale = options.map { Locale(identifier: $0.context.layout.speechLocale) }
        let open = locale?.quotationBeginDelimiter ?? "“"
        let close = locale?.quotationEndDelimiter ?? "”"
        for (index, view) in suggestionBar.arrangedSubviews.enumerated() {
            guard let button = view as? UIButton else { continue }
            let title = choices.indices.contains(index) ? choices[index] : nil
            // The first slot quotes the typed text only when it holds it; a bare prefix gives way to completions.
            // Перше місце бере набране в лапки, лише коли містить його; голий початок поступається доповненням.
            let literal = options.map { !$0.context.word.text.isEmpty && choices.first == $0.context.word.text } ?? false
            let label = index == 0 && literal ? title.map { open + $0 + close } : title
            if button.title(for: .normal) != label {
                button.setTitle(label, for: .normal)
            }
            if button.isEnabled != (title != nil) {
                button.isEnabled = title != nil
                button.isAccessibilityElement = title != nil
            }
            // Empty slots yield their width to visible words before their font needs to shrink.
            // Порожні місця віддають ширину видимим словам до зменшення їхнього шрифту.
            if button.isHidden != (title == nil) { button.isHidden = title == nil }
            suggestionDividers[index].isHidden = index >= choices.count - 1
        }
        updateSuggestionVisibility()
    }

    private func updateSuggestionVisibility() {
        let hidden = !canShowSuggestions || !statusLabel.isHidden || suggestions == nil
        if suggestionBar.isHidden != hidden { suggestionBar.isHidden = hidden }
        let pinyinHidden = !visible || !layout.usesPinyin || page != .letters || pinyin.text.isEmpty
            || !statusLabel.isHidden || pending != nil || trackpad != nil
        if pinyinBar.isHidden != pinyinHidden { pinyinBar.isHidden = pinyinHidden }
        if micDivider.isHidden != hidden { micDivider.isHidden = hidden }
        dictationButton.isHidden = false
        let hideHistory = !visible || pending != nil || !statusLabel.isHidden || trackpad != nil
            || (composing && page == .letters) || !(history.canUndo || history.canRedo)
        // Always the pair, so neither ever moves from under the finger.
        // Завжди парою, тож жодна не зсувається з-під пальця.
        for button in [undoButton, redoButton] where button.isHidden != hideHistory { button.isHidden = hideHistory }
        if undoButton.isEnabled != history.canUndo { undoButton.isEnabled = history.canUndo }
        if redoButton.isEnabled != history.canRedo { redoButton.isEnabled = history.canRedo }
        let trailing = hideHistory ? 0 : -Strip.toolWidth * 2
        let actionsEnabled = visible && pending == nil && trackpad == nil
        if actionsButton.isEnabled != actionsEnabled { actionsButton.isEnabled = actionsEnabled }
        if actionsShown != (page == .actions) {
            actionsShown = page == .actions
            actionsButton.setImage(UIImage(systemName: page == .actions ? "square.grid.2x2.fill" : "square.grid.2x2",
                                           withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        }
        if suggestionTrailing?.constant != trailing { suggestionTrailing?.constant = trailing }
        let recording = pending?.state == .recording
        let waveHidden = !visible || !statusLabel.isHidden
            || !(recording || pending?.state == .finishing)
        if dictationWave.isHidden != waveHidden { dictationWave.isHidden = waveHidden }
        dictationWave.isActive = recording && !waveHidden
    }

    @objc private func suggestionTouched(_ button: UIButton) {
        pressedSuggestion = suggestions.map { (button.tag, $0) }
        keyFeedback()
    }

    @objc private func suggestionTouchCancelled(_ button: UIButton) {
        if pressedSuggestion?.index == button.tag { pressedSuggestion = nil }
    }

    private func applySuggestion(at index: Int) {
        let proxy = textDocumentProxy
        let captured = pressedSuggestion
        pressedSuggestion = nil
        guard canShowSuggestions, statusLabel.isHidden, index == (captured?.index ?? index),
              let suggestions = captured?.options ?? suggestions,
              suggestions.choices.indices.contains(index), suggestionContext(in: proxy) == suggestions.context
        else {
            scheduleSuggestions()
            return
        }
        let word = suggestions.context.word
        composedText = nil
        composedLetter = nil
        wordErased = false
        glided = nil
        if index == 0 || suggestions.replacesFinished, let finished = suggestions.finishedWord {
            // Replace the word before the space and keep the space after it.
            // Замінюємо слово перед пробілом і лишаємо пробіл після нього.
            let choice = suggestions.choices[index]
            if choice == finished {
                learnChoice(choice, context: suggestions.context)
                displaySuggestions(nil)
                return
            }
            edit(.init(removed: finished + " ", inserted: choice + " ")) { proxy in
                for _ in 0...finished.count { proxy.deleteBackward() }
                proxy.insertText(choice + " ")
            }
            noteAutomaticSpace(choice + " ")
            learnChoice(choice, context: suggestions.context)
            displaySuggestions(nil)
            return
        }
        if index == 0, !word.text.isEmpty, suggestions.choices[0] == word.text {
            if word.addsSpace {
                edit(.init(inserted: " ", kind: .typing)) { $0.insertText(" ") }
                noteAutomaticSpace(word.text + " ")
            }
            learnChoice(word.text, context: suggestions.context)
            displaySuggestions(nil)
            return
        }
        let choice = suggestions.choices[index]
        if word.canComplete, choice.hasPrefix(word.text) {
            let suffix = String(word.replacement(choice).dropFirst(word.text.count))
            edit(.init(inserted: suffix)) { $0.insertText(suffix) }
            noteAutomaticSpace(suffix)
            learnChoice(choice, context: suggestions.context)
            displaySuggestions(nil)
            return
        }
        let replacement = word.replacement(choice)
        var inserted = false
        edit(nil) { proxy in
            if word.selected {
                proxy.insertText(replacement)
                inserted = true
                return
            }
            if !word.trailing.isEmpty {
                proxy.adjustTextPosition(byCharacterOffset: word.trailing.utf16.count)
                guard proxy.documentID == suggestions.context.field.document,
                      let moved = suggestionContext(in: proxy)?.word, moved.text == word.text, moved.trailing.isEmpty,
                      !moved.selected else { return }
            }
            for _ in word.text { proxy.deleteBackward() }
            proxy.insertText(replacement)
            inserted = true
        }
        if inserted {
            let removed = word.selected ? suggestions.context.field.selection ?? word.text : word.text
            remember(.init(removed: removed, inserted: replacement))
            noteAutomaticSpace(replacement)
            learnChoice(choice, context: suggestions.context)
        }
        displaySuggestions(nil)
    }

    private func learnChoice(_ choice: String, context: SuggestionContext) {
        Task { [lexicon] in
            await lexicon.recordChoice(choice, after: context.word.previous, layout: context.layout)
        }
    }

    private func buildKeys() {
        // The strip's buttons depend on the page: show them with it, not at the next idle look.
        // Кнопки смуги залежать від сторінки: показуємо їх разом із нею, а не під час наступного погляду.
        defer { updateSuggestionVisibility() }
        touchedKeys.removeAll()
        heldLetters.removeAll()
        committedEarly.removeAll()
        latestTouch = nil
        letterButtons.removeAll()
        shiftButton = nil
        while let row = keys.arrangedSubviews.first { row.removeFromSuperview() }
        let rows: [[KeyboardLayout.Key]]
        switch page {
        case .emoji, .clipboard, .settings, .actions: return
        case .letters: rows = layout.keys
        case .numbers: rows = ["1234567890", "-/:;()₴&@“", ".,?!'"].map { $0.map { .init(String($0)) } }
        case .extended: rows = ["[]{}#%^*+=", "_\\|~<>€£¥•", "…!?“”"].map { $0.map { .init(String($0)) } }
        }
        let letters = page == .letters
        if showsNumberRow {
            let row = UIStackView()
            row.distribution = .fillEqually
            row.spacing = 6
            for digit in "1234567890" {
                let button = key(String(digit), showsPreview: true) { [weak self] in self?.insertLetter(String(digit)) }
                let signs = KeyboardHeldSymbols.shifted(digit, layout: layout)
                addHeldOptions(KeyboardHeldSymbols.options(forDigit: digit, layout: layout), to: button)
                if let sign = signs.first { (button as? TypingKey)?.hints = (nil, sign) }
                row.addArrangedSubview(button)
            }
            keys.addArrangedSubview(row)
        }
        for (index, characters) in rows.enumerated() {
            let row = UIStackView()
            row.distribution = .fillEqually
            row.spacing = 6
            var leadingControl: UIButton?
            var delete: UIButton?
            var firstLetter: UIButton?
            if letters && (layout == .english || layout.usesPinyin) && index == 1 {
                row.isLayoutMarginsRelativeArrangement = true
                row.directionalLayoutMargins = .init(top: 0, leading: 19, bottom: 0, trailing: 19)
            }
            if index == 2 {
                let button: UIButton
                if letters {
                    button = key("", symbol: uppercase ? "shift.fill" : "shift",
                                 accessibility: String(localized: "Shift"), isModifier: true) { [weak self] in
                        guard let self else { return }
                        manualShift = true
                        setUppercase(!uppercase)
                    }
                    shiftButton = button
                } else {
                    button = key(page == .numbers ? "#+=" : "123", isModifier: true) { [weak self] in
                        guard let self else { return }
                        page = page == .numbers ? .extended : .numbers
                        buildKeys()
                    }
                }
                leadingControl = button
                row.addArrangedSubview(button)
            }
            for (place, letter) in characters.enumerated() {
                let title = KeyboardLayout.Key.title(for: letter.output(shift: uppercase && letters))
                let button = key(title, showsPreview: true) { [weak self] in
                    guard let self else { return }
                    insertLetter(letter.output(shift: uppercase && letters))
                }
                if letters { letterButtons.append((button, letter)) }
                if let character = letter.text.first, layout != .hindi || !letters {
                    let symbols = letters && options.symbols
                        ? KeyboardHeldSymbols.symbols(row: index, index: place, layout: layout, digits: !showsNumberRow) : []
                    addHeldOptions(letters ? KeyboardHeldSymbols.options(for: character, layout: layout, symbols: symbols)
                        : KeyboardHeldSymbols.options(forDigit: character, layout: layout), to: button)
                    if !letters, let sign = KeyboardHeldSymbols.shifted(character, layout: layout).first {
                        (button as? TypingKey)?.hints = (nil, sign)
                    }
                    // As on a Mac key: the plain sign in one corner, its Shift sign in the other.
                    // Як на клавіші Mac: звичайний знак в одному куті, знак із Shift — в іншому.
                    if letters, let held = layout.paired[character] {
                        // The right corner always shows what a plain hold gives.
                        // У правому куті завжди те, що дає просте утримання.
                        (button as? TypingKey)?.hints = (String(held), symbols.first)
                    } else if let first = symbols.first { (button as? TypingKey)?.hints = (first, symbols.dropFirst().first) }
                }
                if firstLetter == nil { firstLetter = button }
                row.addArrangedSubview(button)
            }
            if index == 2 {
                // Like the system keyboard, delete on touch-down; touch-up only covers activations
                // that never sent touch-down (VoiceOver).
                // Як системна клавіатура, видаляємо при дотику; відпускання лише підстраховує
                // активації без дотику (VoiceOver).
                let button = key("", symbol: "delete.left", accessibility: String(localized: "Delete"),
                                 isModifier: true) { [weak self] in
                    guard let self else { return }
                    if deletedOnTouchDown { deletedOnTouchDown = false } else { deleteLetter() }
                }
                button.addAction(UIAction { [weak self] _ in
                    guard let self, trackpad == nil else { return }
                    deletedOnTouchDown = true
                    deleteLetter()
                }, for: .touchDown)
                button.addAction(UIAction { [weak self] _ in self?.deletedOnTouchDown = false },
                                 for: [.touchUpOutside, .touchCancel])
                let hold = UILongPressGestureRecognizer(target: self, action: #selector(holdDelete(_:)))
                hold.minimumPressDuration = KeyboardDeletion.holdSeconds
                button.addGestureRecognizer(hold)
                let sweep = UIPanGestureRecognizer(target: self, action: #selector(deleteSwept(_:)))
                sweep.delegate = self
                button.addGestureRecognizer(sweep)
                delete = button
                row.addArrangedSubview(button)
            }
            if index == 2, (!letters || layout == .english || layout.usesPinyin), let firstLetter, let leadingControl, let delete {
                row.distribution = .fill
                NSLayoutConstraint.activate(row.arrangedSubviews.filter { $0 !== firstLetter }.map { view in
                    view.widthAnchor.constraint(equalTo: firstLetter.widthAnchor,
                                                multiplier: view === leadingControl || view === delete ? 1.5 : 1)
                })
            }
            keys.addArrangedSubview(row)
        }
        let bottom = UIStackView()
        bottom.spacing = 6
        bottom.addArrangedSubview(globe)
        let alphabet = layout.isCyrillic ? "АБВ" : layout == .hindi ? "अआ" : layout.usesPinyin ? "拼音" : "ABC"
        let numbers = key(letters ? "123" : alphabet,
                          isModifier: true) { [weak self] in
            guard let self else { return }
            commitPinyin()
            page = letters ? .numbers : .letters
            manualShift = false
            uppercase = false
            refreshAutomaticCase()
            buildKeys()
        }
        bottom.addArrangedSubview(numbers)
        let emoji = key("", symbol: "face.smiling", accessibility: String(localized: "Emoji"), isModifier: true) { [weak self] in
            self?.showEmoji()
        }
        emoji.accessibilityIdentifier = "tacet-emoji"
        bottom.addArrangedSubview(emoji)
        let space = key("", accessibility: String(localized: "Space"), isModifier: true) { [weak self] in
            guard let self else { return }
            insertBoundary(" ")
        }
        let trackpadHold = UILongPressGestureRecognizer(target: self, action: #selector(holdSpace(_:)))
        trackpadHold.minimumPressDuration = 0.38
        space.addGestureRecognizer(trackpadHold)
        let sweep = UIPanGestureRecognizer(target: self, action: #selector(spaceSwept(_:)))
        sweep.delegate = self
        space.addGestureRecognizer(sweep)
        let code = UILabel()
        code.text = layout.rawValue.uppercased()
        code.font = .systemFont(ofSize: 10, weight: .medium)
        code.textColor = .secondaryLabel
        code.isUserInteractionEnabled = false
        code.isAccessibilityElement = false
        code.translatesAutoresizingMaskIntoConstraints = false
        space.addSubview(code)
        NSLayoutConstraint.activate([
            code.rightAnchor.constraint(equalTo: space.rightAnchor, constant: -7),
            code.bottomAnchor.constraint(equalTo: space.bottomAnchor, constant: -4)
        ])
        spaceCodeLabel = code
        spaceKey = space
        updateSpaceLanguage()
        space.accessibilityValue = layout.name
        space.accessibilityHint = String(localized: "Hold and drag to move the cursor.")
        space.configuration?.baseBackgroundColor = Palette.key
        space.setContentHuggingPriority(.defaultLow, for: .horizontal)
        bottom.addArrangedSubview(space)
        let returnKey = key("", symbol: "return", accessibility: String(localized: "Return"),
                            isModifier: true) { [weak self] in
            self?.insertBoundary("\n")
        }
        bottom.addArrangedSubview(returnKey)
        keys.addArrangedSubview(bottom)
        // End the mode key under the first letter in row three, on every page and rotation.
        // Край перемикача режиму збігається з першою літерою третього ряду на всіх сторінках.
        let count = CGFloat(layout.keys[2].count)
        let wideControls = layout == .english || layout.usesPinyin
        let fraction = (wideControls ? 2.5 : 2) / (count + (wideControls ? 3 : 2))
        let modeWidth = numbers.widthAnchor.constraint(equalTo: keys.widthAnchor, multiplier: fraction,
            constant: 6 - fraction * (count + 1) * 6 - (globe.isHidden ? 0 : 46))
        // A visible system globe must not squeeze the mode key below a usable touch target.
        // Видима системна куля не повинна звужувати перемикач нижче зручної ширини дотику.
        modeWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            modeWidth,
            numbers.widthAnchor.constraint(greaterThanOrEqualToConstant: 42),
            emoji.widthAnchor.constraint(equalToConstant: 42),
            returnKey.widthAnchor.constraint(equalToConstant: 90)
        ])
        view.bringSubviewToFront(statusLabel)
        view.bringSubviewToFront(keyPreview)
        scheduleSuggestions()
    }

    /// Show the full name first, then leave the two-letter code on the space bar.
    /// Спочатку показуємо назву мови, потім залишаємо дволітерний код на пробілі.
    private func updateSpaceLanguage() {
        spaceLanguageTask?.cancel()
        spaceLanguageLabel?.removeFromSuperview()
        spaceCodeLabel?.isHidden = false
        guard visible, let spaceKey, let until = spaceLanguageUntil, until > .now else { return }
        spaceCodeLabel?.isHidden = true
        let label = UILabel()
        label.text = layout.name
        label.textColor = .label
        label.font = .systemFont(ofSize: 16)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = false
        label.translatesAutoresizingMaskIntoConstraints = false
        spaceKey.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: spaceKey.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: spaceKey.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: spaceKey.trailingAnchor, constant: -6)
        ])
        spaceLanguageLabel = label
        spaceLanguageTask = Task { [weak self, weak label] in
            do { try await Task.sleep(until: until, clock: .continuous) } catch { return }
            guard let self, let label, visible, spaceLanguageLabel === label else { return }
            spaceCodeLabel?.isHidden = false
            UIView.animate(withDuration: 0.25, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
                label.alpha = 0
            } completion: { _ in label.removeFromSuperview() }
        }
    }

    private func appendPinyin(_ input: String) -> Bool {
        guard layout.usesPinyin, page == .letters, let letter = KeyboardPinyinComposition.letter(input) else { return false }
        let proxy = textDocumentProxy
        guard proxy.isSecureTextEntry != true, proxy.keyboardType != .asciiCapable else { return false }
        switch proxy.keyboardType {
        case .URL, .emailAddress, .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad: return false
        default: break
        }
        clearPinyinIfFieldChanged()
        if pinyin.text.count >= KeyboardPinyinComposition.maximumLength { commitPinyin() }
        if pinyinField == nil { pinyinField = Field(proxy) }
        cancelPending()
        lastEdit = .now
        if errorUntil > Date() {
            errorUntil = .distantPast
            renderState()
        }
        pinyin.append(letter)
        refreshPinyin()
        return true
    }

    private func refreshPinyin() {
        pinyinRefresh?.cancel()
        pinyinCandidates = []
        let text = pinyin.text
        let field = pinyinField
        pinyinBar.display(text, candidates: [])
        updateSuggestionVisibility()
        pinyinRefresh = Task { [weak self] in
            guard let lexicon = self?.pinyinLexicon else { return }
            let candidates = await lexicon.candidates(for: text)
            guard let self, !Task.isCancelled, pinyin.text == text, pinyinField == field else { return }
            clearPinyinIfFieldChanged()
            guard pinyin.text == text else { return }
            pinyinCandidates = candidates
            pinyinBar.display(text, candidates: candidates)
            pinyinRefresh = nil
        }
    }

    private func clearPinyinIfFieldChanged() {
        if let pinyinField, pinyinField != Field(textDocumentProxy) { clearPinyin() }
    }

    private func clearPinyin() {
        guard pinyinField != nil else { return }
        pinyinRefresh?.cancel()
        pinyinRefresh = nil
        pinyin = KeyboardPinyinComposition()
        pinyinField = nil
        pinyinCandidates = []
        pinyinBar.display("", candidates: [])
        updateSuggestionVisibility()
    }

    @discardableResult
    private func commitPinyin(choice: String? = nil, suffix: String = "") -> Bool {
        guard let field = pinyinField, !pinyin.text.isEmpty else { return false }
        guard choice.map(pinyinCandidates.contains) != false else { return false }
        let output = (choice ?? pinyin.text) + suffix
        clearPinyin()
        guard field == Field(textDocumentProxy) else { return false }
        edit(.init(inserted: output)) { $0.insertText(output) }
        if let choice { Task { [pinyinLexicon] in await pinyinLexicon.recordChoice(choice) } }
        return true
    }

    private func deletePinyinLetter() -> Bool {
        clearPinyinIfFieldChanged()
        guard !pinyin.text.isEmpty else { return false }
        pinyin.deleteBackward()
        if pinyin.text.isEmpty { clearPinyin() }
        else { refreshPinyin() }
        return true
    }

    private func insertLetter(_ typed: String) {
        Self.wakeRequest = nil
        spaceShortcut.reset()
        var text = typed
        if let glided {
            self.glided = nil
            if !glided.spaced, typed.first?.isLetter == true,
               textDocumentProxy.documentContextBeforeInput?.hasSuffix(glided.word) == true {
                text = " " + typed
            }
        }
        if commaAfterDigit, text == typed, typed.first?.isLetter == true { text = " " + typed }
        if !typed.isEmpty, "()[]{}«»“”„\"'".contains(typed), wrapSelection(in: typed) { return }
        if KeyboardSpacing.handles(text) {
            if insertMark(text) { return }
        }
        let numberBefore = text == "," && spacesItself && textDocumentProxy.documentContextBeforeInput?.last?.isNumber == true
        defer { if numberBefore { commaAfterDigit = true } }
        // An apostrophe on the 123 page stands inside a word: п'ять, it's. / Апостроф на сторінці 123 — усередині слова.
        if text == "'" || text == "’", page != .letters, !layout.usesPinyin,
           textDocumentProxy.documentContextBeforeInput?.last?.isLetter == true {
            edit(.init(inserted: text, kind: .typing)) { $0.insertText(text) }
            returnToLetters()
            return
        }
        if !appendPinyin(text) {
            if Self.correctingMarks.contains(text) {
                let proxy = textDocumentProxy
                if let fix = automaticFix(before: proxy.documentContextBeforeInput ?? "", in: proxy) {
                    composedText = nil
                    composedLetter = nil
                    wordErased = false
                    edit(.init(removed: fix.typed, inserted: fix.fix + text)) { proxy in
                        for _ in fix.typed { proxy.deleteBackward() }
                        proxy.insertText(fix.fix + text)
                    }
                    undoableFix = (fix.typed, fix.fix + text, fix.previous)
                    guard page == .letters else { return }
                    manualShift = false
                    setUppercase(capitalization == .allCharacters)
                    return
                }
            }
            if Self.correctingMarks.contains(text) { rejectedFix = nil }
            composedLetter = text.last
            if text != typed { history.seal() }
            edit(.init(inserted: text, kind: .typing)) { $0.insertText(text) }
        }
        guard page == .letters else { return }
        manualShift = false
        setUppercase(capitalization == .allCharacters)
    }

    /// Only fields for ordinary text. / Лише поля для звичайного тексту.
    private var spacesItself: Bool {
        let proxy = textDocumentProxy
        guard options.smartSpacing, !layout.usesPinyin, proxy.isSecureTextEntry != true, proxy.autocorrectionType != .no else { return false }
        switch proxy.keyboardType {
        case .URL, .emailAddress, .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad: return false
        default: return true
        }
    }

    private func noteAutomaticSpace(_ end: String) {
        automaticSpace = end.last == " " && options.smartSpacing ? String(end.suffix(16)) : nil
    }

    private func hasAutomaticSpace(_ before: String) -> Bool {
        automaticSpace.map { before.hasSuffix($0) } == true && textDocumentProxy.selectedText?.isEmpty != false
    }

    /// Quotes or a bracket typed over a selection go around it. / Лапки чи дужка поверх виділення стають довкола нього.
    private func wrapSelection(in mark: String) -> Bool {
        let proxy = textDocumentProxy
        // A long selection may reach the keyboard cut short; replacing it would lose text.
        // Довге виділення може дійти до клавіатури обрізаним; заміна втратила б текст.
        guard proxy.isSecureTextEntry != true, let selection = proxy.selectedText, !selection.isEmpty, selection.count <= 1_000,
              let wrapped = KeyboardSpacing.wrapped(selection, in: mark, layout: layout) else { return false }
        if KeyboardSelection.mayBeCut(selection) {
            showError(String(localized: "iOS shows the keyboard only part of a long selection, so it was not wrapped."))
            return true
        }
        composedText = nil
        composedLetter = nil
        wordErased = false
        edit(.init(removed: selection, inserted: wrapped)) { $0.insertText(wrapped) }
        returnToLetters()
        return true
    }

    /// A punctuation mark with its spaces; false when there is nothing to do about them.
    /// Розділовий знак разом із пробілами; false, коли з ними нічого робити не треба.
    private func insertMark(_ text: String) -> Bool {
        let proxy = textDocumentProxy
        guard spacesItself, proxy.selectedText?.isEmpty != false else { return false }
        let typedBefore = proxy.documentContextBeforeInput ?? ""
        let fix = Self.correctingMarks.contains(text) ? automaticFix(before: typedBefore, in: proxy) : nil
        let before = fix.map { String(typedBefore.dropLast($0.typed.count)) + $0.fix } ?? typedBefore
        let plan = KeyboardSpacing.plan(for: text, before: before, after: proxy.documentContextAfterInput ?? "",
                                        automatic: hasAutomaticSpace(typedBefore), spacedMarks: layout == .french)
        guard plan.erase > 0 || plan.addsSpace else { return false }
        if fix == nil { learnCorrectedWord(before: before) }
        wordErased = false
        composedText = nil
        composedLetter = nil
        let removed = (fix?.typed ?? "") + String(repeating: " ", count: plan.erase)
        let inserted = (fix?.fix ?? "") + plan.insert
        edit(.init(removed: removed, inserted: inserted, kind: removed.isEmpty ? .typing : .single)) { proxy in
            for _ in removed { proxy.deleteBackward() }
            proxy.insertText(inserted)
        }
        rejectedFix = nil
        if let fix { undoableFix = (fix.typed, inserted, fix.previous) }
        let now = String(before.dropLast(plan.erase)) + plan.insert
        if plan.addsSpace { noteAutomaticSpace(now) }
        // After a comma come letters; ? ! . : may be followed by one more mark.
        // Після коми йдуть літери; після ? ! . : може бути ще один знак.
        if page != .letters {
            if text == ",", plan.addsSpace { returnToLetters() }
        } else {
            manualShift = false
            setUppercase(capitalization.startsUppercase(after: now))
        }
        return true
    }

    /// A word corrected by hand and finished here is learned if no dictionary has it.
    /// Слово, виправлене власноруч і завершене тут, вивчається, якщо його немає в жодному словнику.
    private func learnCorrectedWord(before: String) {
        guard wordErased, composedLetter != nil || composedText.map({ before.hasSuffix($0) }) == true,
              textDocumentProxy.isSecureTextEntry != true,
              let typed = KeyboardWord(before: before, after: "", selection: nil), !typed.text.isEmpty else { return }
        let activeLayout = layout
        Task { [lexicon] in await lexicon.learnTyped(typed.text, after: typed.previous, layout: activeLayout) }
    }

    private func insertBoundary(_ text: String) {
        glided = nil
        if commitPinyin(choice: pinyinCandidates.first,
                        suffix: text == " " && !pinyinCandidates.isEmpty ? "" : text) {
            spaceShortcut.reset()
            returnToLetters()
            return
        }
        let proxy = textDocumentProxy
        let typedBefore = proxy.documentContextBeforeInput ?? ""
        let literalSpaces = proxy.keyboardType == .URL || proxy.keyboardType == .emailAddress
            || proxy.isSecureTextEntry == true
        let spaceIsOurs = hasAutomaticSpace(typedBefore) && spacesItself
        if text == " ", spaceIsOurs {
            automaticSpace = nil
            // The space is already there; a second quick one still makes a full stop after a word.
            // Пробіл уже стоїть; другий швидкий після слова й далі ставить крапку.
            _ = spaceShortcut.replacesSpace(before: String(typedBefore.dropLast()), after: proxy.documentContextAfterInput,
                                            selection: proxy.selectedText, document: proxy.documentID,
                                            now: ProcessInfo.processInfo.systemUptime)
            returnToLetters()
            return
        }
        let trims = text == "\n" && spaceIsOurs
        var fix = text == " " && !literalSpaces ? automaticFix(before: typedBefore, in: proxy) : nil
        if fix == nil, text == " ", spacesItself, rejectedFix != "-", proxy.selectedText?.isEmpty != false,
           KeyboardSpacing.isDash(typedBefore) { fix = ("-", "–", nil) }
        // Everything below sees the text as it will be once the word is replaced.
        // Усе нижче бачить текст таким, яким він стане після заміни слова.
        let before = fix.map { String(typedBefore.dropLast($0.typed.count)) + $0.fix } ?? typedBefore
        let replace = text == " " && !literalSpaces && spaceShortcut.replacesSpace(
            before: before, after: proxy.documentContextAfterInput,
            selection: proxy.selectedText, document: proxy.documentID, now: ProcessInfo.processInfo.systemUptime)
        let inserted = replace ? ". " : text
        if fix == nil, !literalSpaces { learnCorrectedWord(before: before) }
        wordErased = false
        composedText = nil
        composedLetter = nil
        let step = KeyboardHistory.Step(removed: (fix?.typed ?? "") + (replace || trims ? " " : ""),
                                        inserted: (fix?.fix ?? "") + inserted,
                                        kind: fix == nil && !replace && !trims ? .typing : .single)
        edit(step, keepingSpaceShortcut: text == " " && !literalSpaces) { proxy in
            if let fix {
                for _ in fix.typed { proxy.deleteBackward() }
                proxy.insertText(fix.fix)
            }
            if replace || trims { proxy.deleteBackward() }
            proxy.insertText(inserted)
        }
        rejectedFix = nil
        if let fix, !replace { undoableFix = (fix.typed, fix.fix + inserted, fix.previous) }
        if page != .letters {
            returnToLetters()
        } else {
            manualShift = false
            setUppercase(capitalization.startsUppercase(after: (replace ? String(before.dropLast()) : before) + inserted))
        }
    }

    /// Space and every Return action (including Send) share the same return to letters.
    /// Пробіл і всі дії Enter (зокрема надсилання) однаково повертають до літер.
    private func returnToLetters() {
        guard page != .letters else { return }
        closePanel()
        page = .letters
        manualShift = false
        uppercase = false
        refreshAutomaticCase()
        buildKeys()
    }

    private func deleteLetter() {
        Self.wakeRequest = nil
        spaceShortcut.reset()
        if deletePinyinLetter() { return }
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        let hadSelection = proxy.selectedText?.isEmpty == false
        glided = nil
        // Right after an automatic replacement, backspace brings back what was typed, and the word is
        // learned so that it is never replaced again.
        // Одразу після автоматичної заміни стирання повертає набране, а слово запам'ятовується, щоб
        // більше ніколи не замінюватися.
        if let undo = undoableFix, !hadSelection, before.hasSuffix(undo.replaced) {
            composedText = nil
            composedLetter = nil
            wordErased = false
            rejectedFix = undo.typed
            edit(.init(removed: undo.replaced, inserted: undo.typed)) { proxy in
                for _ in undo.replaced { proxy.deleteBackward() }
                proxy.insertText(undo.typed)
            }
            let activeLayout = layout
            Task { [lexicon] in await lexicon.learnTyped(undo.typed, after: undo.previous, layout: activeLayout) }
            return
        }
        // Erasing letters of a word and typing others is still writing that word.
        // Стерти кілька літер слова й набрати інші — це й далі набір того самого слова.
        let remaining = hadSelection ? before : String(before.dropLast())
        composedText = remaining.last?.isLetter == true ? String(remaining.suffix(48)) : nil
        composedLetter = nil
        if !hadSelection, before.last?.isLetter == true { wordErased = true }
        erase(before: before, selected: hadSelection ? proxy.selectedText : nil, count: 1)
        guard page == .letters else { return }
        manualShift = false
        setUppercase(capitalization.startsUppercase(after: hadSelection ? before : String(before.dropLast())))
    }

    private func refreshCaseAfterExternalChange() {
        guard touchedKeys.isEmpty, .now - lastEdit >= .milliseconds(160) else { return }
        refreshAutomaticCase()
    }

    private func refreshAutomaticCase() {
        guard visible, page == .letters, !manualShift else { return }
        guard layout.supportsAutomaticCapitalization else {
            capitalization = .none
            setUppercase(false)
            return
        }
        let proxy = textDocumentProxy
        switch proxy.autocapitalizationType ?? .sentences {
        case .none: capitalization = .none
        case .sentences: capitalization = .sentences
        case .words: capitalization = .words
        case .allCharacters: capitalization = .allCharacters
        @unknown default: capitalization = .none
        }
        setUppercase(capitalization.startsUppercase(after: proxy.documentContextBeforeInput ?? ""))
    }

    private func setUppercase(_ value: Bool) {
        guard uppercase != value else { return }
        uppercase = value
        guard !caseRenderPending else { return }
        caseRenderPending = true
        DispatchQueue.main.async { [weak self] in self?.renderLetterCase() }
    }

    private func renderLetterCase() {
        caseRenderPending = false
        shiftButton?.configuration?.image = UIImage(systemName: uppercase ? "shift.fill" : "shift",
                                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        for (button, letter) in letterButtons {
            let title = KeyboardLayout.Key.title(for: letter.output(shift: uppercase))
            if button.title(for: .normal) != title { button.setTitle(title, for: .normal) }
            button.accessibilityLabel = title
        }
    }

    @objc private func showKeyPreview(_ button: UIButton) {
        guard latestTouch === button, let title = button.title(for: .normal) else { return }
        showKeyPreview(button, title: title)
    }

    private func showKeyPreview(_ button: UIButton, title: String) {
        guard trackpad == nil else { return }
        previewDismissal?.cancel()
        previewButton = button
        previewStarted = .now
        keyPreview.frame = KeyboardPreview.frame(
            above: button.convert(button.bounds.insetBy(dx: 0, dy: rowPadding), to: view), inside: view.bounds
        )
        keyPreview.text = title
        keyPreview.isHidden = false
    }

    @objc private func endKeyPreview(_ button: UIButton) {
        guard previewButton === button else { return }
        previewDismissal?.cancel()
        let earliest = previewStarted + .milliseconds(120)
        previewDismissal = Task { [weak self] in
            do { try await Task.sleep(until: earliest, clock: .continuous) } catch { return }
            self?.clearPreview()
        }
    }

    private func clearPreview() {
        previewDismissal?.cancel()
        previewDismissal = nil
        previewButton = nil
        keyPreview.isHidden = true
    }

    /// One typing tap for both the haptic engine and the UIKit fallback (owner: +10% from 0.33,
    /// +15% on 2026-12-06: 0.363 → 0.417, +15% on 2026-12-10: 0.417 → 0.480). Only the strength
    /// changes: the pulse stays 8 ms long with the same sharpness, so it is stronger, not longer.
    /// Сила дотику під час набору для обох механізмів (власник: +10% від 0.33, потім двічі по +15%).
    /// Змінюється лише сила: імпульс лишається 8 мс з тією самою різкістю — сильніший, а не довший.
    static let typingIntensity: CGFloat = 0.480
    /// Lighter tick for held-delete repeats, raised by the same steps (0.25 → 0.275 → 0.316 → 0.363).
    /// Легший імпульс для повторів видалення, посилений на ті самі відсотки.
    static let repeatIntensity: CGFloat = 0.363

    /// iOS stops a haptic engine without telling the keyboard (the host app is suspended, the system
    /// resets the haptics service). Without a handler the pulse then fails for the rest of the process
    /// and every tap falls back to the UIKit impact, whose longer tail feels heavy. Rebuild instead,
    /// at most once every two seconds so a broken service cannot cause a loop.
    /// iOS зупиняє двигун хаптики без повідомлення клавіатурі (застосунок призупинено, служба скинута).
    /// Без обробника імпульс далі не спрацьовує, а кожен дотик іде через довший хвіст UIKit, який
    /// відчувається важчим. Тому перебудовуємо двигун не частіше за раз на дві секунди.
    private func recoverTypingPulse() {
        guard visible, ContinuousClock.now >= typingPulseRetryAfter else { return }
        typingPulseRetryAfter = .now + .seconds(2)
        prepareTypingPulse()
    }

    private func discardTypingEngine() {
        typingPulse = nil
        // The handlers are not optional: silence them so a deliberate stop does not trigger a rebuild.
        // Обробники не опціональні: глушимо їх, щоб навмисна зупинка не запускала перебудову.
        typingEngine?.stoppedHandler = { _ in }
        typingEngine?.resetHandler = {}
        typingEngine?.stop(completionHandler: nil)
        typingEngine = nil
    }

    private func prepareTypingPulse() {
        discardTypingEngine()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = try? CHHapticEngine() else { return }
        engine.playsHapticsOnly = true
        engine.stoppedHandler = { [weak self, weak engine] _ in
            Task { @MainActor in
                guard let self, let engine, self.typingEngine === engine else { return }
                self.typingPulse = nil
                self.recoverTypingPulse()
            }
        }
        engine.resetHandler = { [weak self, weak engine] in
            Task { @MainActor in
                guard let self, let engine, self.typingEngine === engine else { return }
                self.typingPulse = nil
                self.recoverTypingPulse()
            }
        }
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: Float(Self.typingIntensity)),
            .init(parameterID: .hapticSharpness, value: 0.9)
        ], relativeTime: 0, duration: 0.008)
        guard let pattern = try? CHHapticPattern(events: [event], parameters: []),
              let player = try? engine.makePlayer(with: pattern) else { return }
        typingEngine = engine
        engine.start { [weak self, weak engine] error in
            Task { @MainActor in
                guard error == nil, let self, let engine, self.typingEngine === engine else { return }
                self.typingPulse = player
            }
        }
    }

    @objc private func keyFeedback() {
        noteActivity()
        if typingEngine == nil { recoverTypingPulse() }
        if let typingPulse {
            do {
                try typingPulse.start(atTime: CHHapticTimeImmediate)
                return
            } catch {
                self.typingPulse = nil
                recoverTypingPulse()
            }
        }
        impact(intensity: Self.typingIntensity)
    }

    private func impact(intensity: CGFloat) {
        feedback?.impactOccurred(intensity: intensity)
        // An impact ends the prepared state; warm the engine for the next typing touch.
        // Після імпульсу підготовка скидається; готуємо механізм до наступного дотику під час набору.
        feedback?.prepare()
    }

    @objc private func keyTouched(_ button: UIButton) {
        guard trackpad == nil else { return }
        // Like the system keyboard, a letter still held when the next key goes down is typed first,
        // so fast overlapping taps keep their order.
        // Як у системній клавіатурі, літера, яку ще тримають у момент дотику до наступної клавіші,
        // вводиться першою, тож швидкі дотики «внахлест» зберігають порядок.
        for held in heldLetters where held !== button {
            held.sendActions(for: .primaryActionTriggered)
            committedEarly.insert(ObjectIdentifier(held))
        }
        heldLetters.removeAll()
        if button is TypingKey { heldLetters.append(button) }
        verticalCursorMove?.cancel()
        touchedKeys.insert(ObjectIdentifier(button))
        latestTouch = button
        if button is TypingKey { showKeyPreview(button) }
        else { clearPreview() }
        keyFeedback()
    }

    @objc private func keyTouchCancelled(_ button: UIButton) {
        touchedKeys.remove(ObjectIdentifier(button))
        heldLetters.removeAll { $0 === button }
        committedEarly.remove(ObjectIdentifier(button))
        scheduleSuggestions()
    }

    @objc private func holdDelete(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard trackpad == nil else { return }
            clearPinyinIfFieldChanged()
            if !pinyin.text.isEmpty {
                deleteRepeat?.cancel()
                deleteRepeat = Task { [weak self] in
                    while !Task.isCancelled {
                        guard let self, deletePinyinLetter() else { self?.endDeleteRepeat(); return }
                        impact(intensity: Self.repeatIntensity)
                        do { try await Task.sleep(for: KeyboardDeletion.interval(for: .character)) } catch { return }
                    }
                }
                return
            }
            let start = ContinuousClock.now
            let document = textDocumentProxy.documentID
            deleteRepeat?.cancel()
            cancelSuggestionRefresh()
            displaySuggestions(nil)
            deleteRepeat = Task { [weak self] in
                var crossedEmptyContext = false
                var waits = 0
                while !Task.isCancelled {
                    guard let self, visible, textDocumentProxy.documentID == document else {
                        self?.endDeleteRepeat()
                        return
                    }
                    let unit = KeyboardDeletion.unit(after: .now - start + .seconds(KeyboardDeletion.holdSeconds))
                    let proxy = textDocumentProxy
                    let selected = proxy.selectedText?.isEmpty == false
                    // The next step is counted only from what the field shows after the previous one.
                    // Наступний крок рахується лише від того, що поле показує після попереднього.
                    if !selected, isBehind(proxy.documentContextBeforeInput ?? "") {
                        waits += 1
                        if waits < 60 {
                            do { try await Task.sleep(for: .milliseconds(15)) } catch { return }
                            continue
                        }
                        // The field does not say what goes: no undo is better than a wrong one.
                        // Поле не каже, що стирається: краще без «назад», ніж із хибним.
                        history.clear()
                        erased = nil
                    }
                    waits = 0
                    let count = selected ? 1 : KeyboardDeletion.count(in: proxy.documentContextBeforeInput ?? "", unit: unit)
                    guard count > 0 || !crossedEmptyContext else {
                        endDeleteRepeat()
                        return
                    }
                    crossedEmptyContext = count == 0
                    erase(before: proxy.documentContextBeforeInput ?? "", selected: selected ? proxy.selectedText : nil,
                          count: count)
                    // A lighter tick for repeats, so a long hold does not buzz.
                    // Легший імпульс для повторів, щоб довге утримання не «гуділо».
                    if count > 0 { impact(intensity: Self.repeatIntensity) }
                    do { try await Task.sleep(for: KeyboardDeletion.interval(for: unit)) } catch { return }
                }
            }
        case .changed:
            if let key = gesture.view, !key.bounds.insetBy(dx: -8, dy: -8).contains(gesture.location(in: key)) {
                endDeleteRepeat()
            }
        case .ended, .cancelled, .failed:
            endDeleteRepeat()
        default:
            break
        }
    }

    private func endDeleteRepeat() {
        guard let task = deleteRepeat else { return }
        deleteRepeat = nil
        task.cancel()
        manualShift = false
        refreshAutomaticCase()
        scheduleSuggestions()
    }

    @objc private func holdSpace(_ gesture: UILongPressGestureRecognizer) {
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            commitPinyin()
            endDeleteRepeat()
            cancelPending()
            spaceShortcut.reset()
            trackpad = Trackpad(document: textDocumentProxy.documentID, anchor: point)
            Self.wakeRequest = nil
            keys.alpha = 0.35
            clearPreview()
            cancelSuggestionRefresh()
            displaySuggestions(nil)
            keyFeedback()
            renderState()
        case .changed:
            moveCursor(to: point)
        case .ended, .cancelled, .failed:
            endTrackpad()
        default:
            break
        }
    }

    private func moveCursor(to point: CGPoint) {
        guard var trackpad, verticalCursorMove == nil else { return }
        let proxy = textDocumentProxy
        guard proxy.documentID == trackpad.document else {
            endTrackpad()
            return
        }
        let dx = point.x - trackpad.anchor.x
        let dy = point.y - trackpad.anchor.y
        if abs(dy) >= 20, abs(dy) > abs(dx) {
            trackpad.anchor = point
            self.trackpad = trackpad
            moveCursorVertically(in: proxy, down: dy > 0)
        } else {
            let steps = max(-12, min(12, Int(dx / 7)))
            guard steps != 0 else { return }
            let offset = KeyboardCursor.horizontalOffset(before: proxy.documentContextBeforeInput,
                                                         after: proxy.documentContextAfterInput, steps: steps)
            trackpad.anchor.x += CGFloat(steps) * 7
            trackpad.anchor.y = point.y
            self.trackpad = trackpad
            proxy.adjustTextPosition(byCharacterOffset: offset == 0 ? steps.signum() : offset)
        }
    }

    private func moveCursorVertically(in proxy: UITextDocumentProxy, down: Bool) {
        let before = proxy.documentContextBeforeInput ?? ""
        let after = proxy.documentContextAfterInput ?? ""
        let offset = KeyboardCursor.verticalOffset(before: before, after: after, down: down)
        if offset != 0 {
            proxy.adjustTextPosition(byCharacterOffset: offset)
            return
        }

        // Wait for the host to publish the new paragraph after moving the cursor.
        // Чекаємо, доки поле надасть новий абзац після руху курсора.
        let direction = down ? 1 : -1
        let distance = down ? after.utf16.count : before.utf16.count
        let column = KeyboardCursor.column(before: before)
        let document = proxy.documentID
        proxy.adjustTextPosition(byCharacterOffset: direction * (distance + 1))
        verticalCursorMove = Task { [weak self] in
            defer { self?.verticalCursorMove = nil }
            do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
            guard let self, visible, textDocumentProxy.documentID == document,
                  textDocumentProxy.selectedText?.isEmpty != false else { return }
            let adjacentBefore = textDocumentProxy.documentContextBeforeInput ?? ""
            let adjacentAfter = textDocumentProxy.documentContextAfterInput ?? ""
            let offset = KeyboardCursor.offset(toColumn: column, before: adjacentBefore, after: adjacentAfter)
            if offset != 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: offset) }
        }
    }

    private func endTrackpad() {
        guard trackpad != nil else { return }
        trackpad = nil
        keys.alpha = 1
        manualShift = false
        refreshAutomaticCase()
        renderState()
        scheduleSuggestions()
    }

    private var keyBackgroundInsets: NSDirectionalEdgeInsets {
        .init(top: rowPadding, leading: 0, bottom: rowPadding, trailing: 0)
    }

    private func key(_ title: String, symbol: String? = nil, accessibility: String? = nil,
                     isModifier: Bool = false, showsPreview: Bool = false, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .fixed
        configuration.background.cornerRadius = 7
        configuration.background.backgroundInsets = keyBackgroundInsets
        if let symbol {
            configuration.image = UIImage(systemName: symbol,
                                          withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        } else {
            configuration.title = title
        }
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: isModifier ? 16 : 23, weight: .regular)
            return attributes
        }
        configuration.baseBackgroundColor = isModifier ? Palette.modifier : Palette.key
        configuration.baseForegroundColor = .label
        configuration.contentInsets = isModifier ? .init(top: 0, leading: 4, bottom: 0, trailing: 4) : .zero
        let button: UIButton = showsPreview ? TypingKey(title: title, color: Palette.key, inset: rowPadding)
            : UIButton(configuration: configuration)
        button.isExclusiveTouch = false
        button.addAction(UIAction { [weak self, weak button] _ in
            guard let self, let button else { return }
            touchedKeys.remove(ObjectIdentifier(button))
            heldLetters.removeAll { $0 === button }
            if committedEarly.remove(ObjectIdentifier(button)) != nil { return }
            guard trackpad == nil else { return }
            let previewTitle = showsPreview && latestTouch === button ? button.title(for: .normal) : nil
            action()
            if let previewTitle, latestTouch === button, button.window != nil {
                if previewButton !== button || keyPreview.isHidden { showKeyPreview(button, title: previewTitle) }
                endKeyPreview(button)
            }
            if !showsPreview { scheduleSuggestions() }
        }, for: .primaryActionTriggered)
        button.addTarget(self, action: #selector(keyTouched(_:)), for: .touchDown)
        button.addTarget(self, action: #selector(keyTouchCancelled(_:)), for: [.touchUpOutside, .touchCancel])
        if showsPreview {
            button.addTarget(self, action: #selector(showKeyPreview(_:)), for: .touchDragEnter)
            button.addTarget(self, action: #selector(endKeyPreview(_:)),
                             for: [.touchUpOutside, .touchDragExit, .touchCancel])
        }
        button.accessibilityLabel = accessibility ?? title
        return button
    }

    /// The sure fix for the word that ends the text before the caret, if the field is still as it was
    /// when the fix was computed and nothing is selected.
    /// Певне виправлення слова, яким закінчується текст перед курсором, якщо поле не змінилося відтоді,
    /// як виправлення пораховано, і нічого не виділено.
    private func automaticFix(before: String, in proxy: UITextDocumentProxy) -> (typed: String, fix: String, previous: String?)? {
        guard correctsAutomatically, proxy.selectedText?.isEmpty != false, proxy.isSecureTextEntry != true,
              proxy.autocorrectionType != .no else { return nil }
        if let sure = sureFix, sure.typed != rejectedFix, sure.before == before, before.hasSuffix(sure.typed) {
            return (sure.typed, sure.fix, KeyboardWord.precedingWord(in: String(before.dropLast(sure.typed.count))))
        }
        let word = String(before.reversed().prefix(while: \.isLetter).reversed())
        guard word != rejectedFix, composedLetter != nil || composedText != nil,
              let fix = KeyboardSpacing.withoutDoubleCapital(word) else { return nil }
        return (word, fix, KeyboardWord.precedingWord(in: String(before.dropLast(word.count))))
    }

    /// Every change of the text goes through here with what it removes and inserts, so it can be undone.
    /// Nil only when the caller records the step itself.
    /// Кожна зміна тексту проходить тут разом із вилученим і вставленим, щоб її можна було скасувати.
    /// Nil — лише коли дію записує сам виклик.
    private func edit(_ step: KeyboardHistory.Step?, keepingSpaceShortcut: Bool = false,
                      _ action: (UITextDocumentProxy) -> Void) {
        guard fieldTask == nil else { return }
        let selection = syncHistory()
        sureFix = nil
        undoableFix = nil
        automaticSpace = nil
        commaAfterDigit = false
        Self.wakeRequest = nil
        if !keepingSpaceShortcut { spaceShortcut.reset() }
        cancelPending()
        noteEdit()
        erased = nil
        lastEdit = .now
        let wasComposing = composing
        composing = step?.kind == .typing && step?.inserted.last.map { $0.isLetter || "'’ʼ-".contains($0) } == true
        defer { if composing != wasComposing { updateSuggestionVisibility() } }
        action(textDocumentProxy)
        if let selection, KeyboardSelection.mayBeCut(selection) {
            // Only part of what has just gone is known: an undo would bring back a mangled text.
            // Відома лише частина щойно вилученого: «назад» повернув би покалічений текст.
            history.clear()
            updateSuggestionVisibility()
        } else if var step {
            // Typing over a selection removes it. / Набір поверх виділення вилучає його.
            if step.removed.isEmpty, let selection, !selection.isEmpty {
                step.removed = selection
                step.kind = .single
            }
            remember(step)
        }
        scheduleSuggestions()
    }

    private func remember(_ step: KeyboardHistory.Step) {
        guard recordsHistory else { return }
        history.record(step)
        updateSuggestionVisibility()
    }

    /// After a pause the user may have moved the caret, selected text, sent the message or changed fields.
    /// Within a burst of keys none of that is possible, so the host is not asked on every letter.
    /// Після паузи користувач міг пересунути курсор, виділити текст, надіслати повідомлення чи змінити
    /// поле. У швидкій серії натискань це неможливо, тож застосунок не питаємо на кожну літеру.
    private func syncHistory() -> String? {
        guard .now - lastEdit > .milliseconds(250) else { return nil }
        let proxy = textDocumentProxy
        recordsHistory = proxy.isSecureTextEntry != true && layout != .hindi
        let document = proxy.documentID
        if document != historyDocument { history.clear() }
        historyDocument = document
        history.sync(before: proxy.documentContextBeforeInput ?? "", hasText: proxy.hasText, pause: .now - lastEdit)
        return proxy.selectedText
    }

    /// Deletes backwards and remembers what went away. At the start of a paragraph many apps show no text
    /// before the caret although a line break is there.
    /// Стирає назад і запам'ятовує вилучене. На початку абзацу багато застосунків не показують тексту
    /// перед курсором, хоча там є розрив рядка.
    /// Whether `before` still shows text the last deletion took away. / Чи `before` ще показує вже стерте.
    private func isBehind(_ before: String) -> Bool {
        guard let erased else { return false }
        return before.count > erased.to.count && erased.from.hasPrefix(before) && before.hasPrefix(erased.to)
    }

    private func erase(before shown: String, selected: String?, count: Int) {
        let selection = selected.flatMap { $0.isEmpty ? nil : $0 }
        var before = shown
        if selection == nil, isBehind(shown), let erased, .now - erased.at < .seconds(1) {
            // Nothing is known about what lies further back. / Що лежить далі, невідомо.
            if erased.to.isEmpty { history.clear() }
            before = erased.to
        }
        if let selection, KeyboardSelection.mayBeCut(selection) {
            history.clear()
            edit(nil) { $0.deleteBackward() }
            updateSuggestionVisibility()
            return
        }
        let repeats = selection == nil ? max(1, count) : 1
        let removed = selection ?? String(before.suffix(repeats))
        let known = !removed.isEmpty
        let rest = selection == nil ? String(before.dropLast(repeats)) : before
        edit(known ? .init(removed: removed, kind: selection == nil ? .deleting : .single,
                           context: String(rest.suffix(KeyboardHistory.contextLength))) : nil) { proxy in
            for _ in 0..<repeats { proxy.deleteBackward() }
        }
        if selection == nil { erased = (before, rest, .now) }
        if !known, textDocumentProxy.documentContextBeforeInput?.isEmpty == false {
            remember(.init(removed: "\n", kind: .deleting))
        }
    }

    /// iOS hands over only the start and the end of a long selection. The whole of it therefore comes from the
    /// clipboard: the user copies it, the keyboard checks that it is the selected text, and the answer goes over
    /// the selection as one insertion. Nothing moves the caret or deletes by count (owner, 2026-12-31: every
    /// attempt to do so damaged text). True when the action waits for that or was refused.
    /// iOS віддає з довгого виділення лише початок і кінець. Тому цілим його беремо з буфера: користувач його
    /// копіює, клавіатура перевіряє, що це саме виділене, і відповідь лягає поверх виділення однією вставкою.
    /// Ніщо не водить курсором і не стирає за лічбою: кожна така спроба псувала текст. Істина, коли дія
    /// чекає на це або відхилена.
    private func readsSelectionFirst(then action: @escaping () -> Void) -> Bool {
        let proxy = textDocumentProxy
        guard pending == nil, let selected = proxy.selectedText, KeyboardSelection.mayBeCut(selected) else { return false }
        let board = UIPasteboard.general
        let count = board.changeCount
        if copied?.shown == selected, copied?.count == count { return false }
        guard copyTask == nil else { return true }
        let ask = String(localized: "Long selection: tap «Copy» above it, then tap again.")
        // A copy made before the last change here may be an older version of the text.
        // Копія, зроблена до останньої зміни тут, може бути старою версією тексту.
        guard count != countBeforeEdit, board.hasStrings else {
            showError(ask, seconds: 6)
            return true
        }
        let document = proxy.documentID
        copyTask = Task { [weak self] in
            let text = await Task.detached(priority: .userInitiated) { UIPasteboard.general.string }.value
            guard let self else { return }
            copyTask = nil
            guard !Task.isCancelled, visible, textDocumentProxy.documentID == document,
                  textDocumentProxy.selectedText == selected else { return }
            guard let text else {
                showError(String(localized: "iOS did not allow pasting."))
                return
            }
            guard KeyboardSelection.isWhole(text, of: selected) else {
                showError(ask, seconds: 6)
                return
            }
            copied = (selected, text, count)
            action()
        }
        return true
    }

    /// After a change made here a copy taken earlier may be out of date. The count is read once per burst of keys.
    /// Після зміни тут зроблена раніше копія може бути застарілою. Лічильник читаємо раз на серію натискань.
    private func noteEdit() {
        copied = nil
        guard !countPending, hasFullAccess else { return }
        countPending = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self else { return }
            countBeforeEdit = UIPasteboard.general.changeCount
            countPending = false
        }
    }

    private func fullText(of field: Field) -> String? {
        copied.flatMap { $0.shown == field.selection ? $0.text : nil }
    }

    // MARK: Replacement check (temporary, remove before the App Store)
    // Перевірка заміни (тимчасова, прибрати перед App Store): стирає весь текст поля й вставляє його ж назад.

    private var readCheck: Task<Void, Never>?
    /// Reading or replacing the whole text of the field: other actions wait, and the caret moves by our hand.
    /// Читання чи заміна всього тексту поля: інші дії чекають, а курсор рухаємо самі.
    private var fieldTask: Task<Void, Never>?
    /// The slowest answer of the field in this run, ms. The waits for silence follow it.
    /// Найповільніша відповідь поля за цей запуск, мс. Від неї залежать паузи очікування.
    private var fieldLag = 0
    private var patience: Int { max(300, fieldLag * 4) }

    /// Reads the whole field twice, saves it to the dictation history, erases it, puts the very same text back
    /// and reads it again. Nothing is erased unless both readings agree and the text is saved.
    /// Двічі читає все поле, зберігає в історію диктувань, стирає, вставляє той самий текст і читає знову.
    /// Нічого не стирається, доки обидва читання не збіглися й текст не збережено.
    private func checkReplacing() {
        guard pending == nil, trackpad == nil, readCheck == nil, fieldTask == nil, textDocumentProxy.isSecureTextEntry != true else { return }
        showError("Перевіряю заміну… не торкайтесь клавіатури", seconds: 180)
        keys.isUserInteractionEnabled = false
        fieldLag = 0
        let document = textDocumentProxy.documentID
        readCheck = Task { [weak self] in
            let started = ContinuousClock.now
            let (stage, first, after) = await self?.roundTrip(document) ?? ("gone", nil, nil)
            guard let self else { return }
            readCheck = nil
            keys.isUserInteractionEnabled = true
            let spent = started.duration(to: .now).components
            let seconds = Double(spent.seconds) + Double(spent.attoseconds) / 1e18
            let lines = first.map { $0.filter(\.isNewline).count } ?? -1
            let report = String(format: "stage %@ first %d after %d lines %d lag_ms %d seconds %.1f",
                                stage, first?.count ?? -1, after?.count ?? -1, lines, fieldLag, seconds)
            if let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
                try? (report + "\n").write(to: cache.appendingPathComponent("read-check.txt"), atomically: true, encoding: .utf8)
            }
            showError(stage == "ok" ? "Заміна точна: \(first?.count ?? 0) зн., переносів \(lines), \(Int(seconds.rounded())) с."
                      : "ЗБІЙ \(stage) \(first?.count ?? -1)/\(after?.count ?? -1). Нічого не надсилайте; оригінал (якщо прочитано) в історії диктувань.",
                      seconds: 60)
        }
    }

    private func roundTrip(_ document: UUID?) async -> (String, String?, String?) {
        await calibrate(document)
        guard let first = await readWhole(document), !first.isEmpty else { return ("read", nil, nil) }
        let second = await readWhole(document)
        guard second == first else { return ("read-twice", first, second) }
        guard (try? DictationBridge.addDictation(first)) != nil else { return ("save", first, nil) }
        guard await erase(first, document) else { return ("erase", first, nil) }
        textDocumentProxy.insertText(first)
        guard await shows(first, document) else { return ("insert", first, nil) }
        let back = await readWhole(document)
        return (back == first ? "ok" : "compare", first, back)
    }

    // MARK: Command about the whole field
    // Команда щодо всього тексту поля.

    /// One step back and forth times the field. / Крок назад і вперед вимірює швидкість поля.
    private func calibrate(_ document: UUID?) async {
        _ = await step(-1, document, patience: 1_500)
        _ = await step(1, document, patience: 1_500)
    }

    /// Runs one walk over the field with the keys locked; the returned text is an error to show.
    /// Виконує один прохід полем із вимкненими клавішами; повернутий рядок — повідомлення про помилку.
    private func walk(_ message: String, _ work: @escaping (KeyboardController, UUID?) async -> String?) {
        guard fieldTask == nil else { return }
        commitPinyin()
        fieldLag = 0
        keys.isUserInteractionEnabled = false
        showError(message, seconds: 180)
        let document = textDocumentProxy.documentID
        fieldTask = Task { [weak self] in
            guard let self else { return }
            let failure = await work(self, document)
            guard !Task.isCancelled else { return }
            fieldTask = nil
            pending = nil
            keys.isUserInteractionEnabled = true
            errorUntil = .distantPast
            if let failure { showError(failure, seconds: 10) }
            refreshAutomaticCase()
            renderState()
            scheduleSuggestions()
        }
    }

    /// A voice command about everything in the field, or with nil its correction.
    /// Голосова команда щодо всього тексту поля, а з nil — його виправлення.
    private func rewriteWhole(_ command: String?) {
        _ = syncHistory()
        lastEdit = .now
        let message = command.map { String(localized: "Doing it: “\($0)”. Don’t touch the text.") }
            ?? String(localized: "Fixing the text. Don’t touch it.")
        walk(message) { keyboard, document in await keyboard.rewrite(command, document) }
    }

    private func rewrite(_ command: String?, _ document: UUID?) async -> String? {
        let unread = String(localized: "Could not read the whole text. Nothing was changed.")
        await calibrate(document)
        // Two equal readings, or nothing is touched. / Два однакові читання, інакше нічого не чіпаємо.
        guard let old = await readWhole(document), !old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              await readWhole(document) == old else { return unread }
        guard !SelectionEditLimits.isTooLong(old) else { return DictationBridge.BridgeError.selectionTooLong.localizedDescription }
        let field = Field(textDocumentProxy), hadText = textDocumentProxy.hasText
        let new: String
        do {
            guard let result = try await voice.rewrite(old, command: command, layout: layout) else {
                return command == nil ? String(localized: "No mistakes found in the text.")
                    : String(localized: "The command could not be done. The text was left as it is.")
            }
            new = result
        } catch { return error.localizedDescription }
        let changed = String(localized: "The text changed meanwhile, so it was left as it is.")
        guard visible, textDocumentProxy.documentID == document, Field(textDocumentProxy) == field,
              textDocumentProxy.hasText == hadText else { return changed }
        // Both texts are kept, so that neither is lost if the field fails. / Зберігаємо обидва тексти.
        guard (try? DictationBridge.addDictation(old)) != nil, (try? DictationBridge.addDictation(new)) != nil else { return changed }
        if let stage = await swapWhole(old, for: new, document) {
            return String(localized: "The text could not be replaced (\(stage)). The original is in Actions ⊞ → Dictation history.")
        }
        lastEdit = .now
        remember(.init(removed: old, inserted: new, kind: .whole))
        noteEdit()
        return nil
    }

    /// Puts `new` in place of `old`, the whole text of the field. Returns the stage that failed.
    /// Ставить `new` замість `old` — усього тексту поля. Повертає етап, на якому стався збій.
    private func swapWhole(_ old: String, for new: String, _ document: UUID?) async -> String? {
        guard await erase(old, document) else { return "erase" }
        textDocumentProxy.insertText(new)
        guard await shows(new, document) else { return "insert" }
        return await readWhole(document) == new ? nil : "compare"
    }

    /// Undo and redo of a whole-field replacement go the same careful way, not as one burst of deletions.
    /// «Назад» і «вперед» для заміни всього тексту йдуть тим самим обережним шляхом, а не чергою стирань.
    private func swapHistory(_ step: KeyboardHistory.Step, back: Bool) {
        let from = back ? step.inserted : step.removed, to = back ? step.removed : step.inserted
        walk(String(localized: "Restoring the text. Don’t touch it.")) { keyboard, document in
            await keyboard.calibrate(document)
            guard await keyboard.readWhole(document) == from else {
                return String(localized: "The text changed meanwhile, so it was left as it is.")
            }
            try? DictationBridge.addDictation(to)
            if let stage = await keyboard.swapWhole(from, for: to, document) {
                return String(localized: "The text could not be replaced (\(stage)). The original is in Actions ⊞ → Dictation history.")
            }
            keyboard.history.moveWhole(back: back)
            keyboard.lastEdit = .now
            keyboard.updateSuggestionVisibility()
            return nil
        }
    }

    /// Deletes exactly `old.count` characters from the end of the field in portions, each only after the field
    /// shows what should be left. The count comes from `old`, never from what the field shows. On any doubt
    /// puts the deleted part back and returns false.
    /// Стирає з кінця поля рівно `old.count` знаків порціями, кожну лише після того, як поле показало решту.
    /// Кількість береться з `old`, а не з відповіді поля. За будь-якого сумніву повертає стерте й дає false.
    private func erase(_ old: String, _ document: UUID?) async -> Bool {
        let proxy = textDocumentProxy
        // The caret must stand right after the end of what was read. / Курсор має стояти одразу після прочитаного.
        guard old.hasSuffix(proxy.documentContextBeforeInput ?? ""), proxy.documentContextAfterInput?.isEmpty != false else { return false }
        var left = old
        func putBack() -> Bool {
            // Never into another chat or a hidden keyboard's field. / Ніколи в інший чат чи поле.
            guard visible, textDocumentProxy.documentID == document else { return false }
            let gone = String(old.dropFirst(left.count))
            if !gone.isEmpty { textDocumentProxy.insertText(gone) }
            return false
        }
        while !left.isEmpty {
            guard visible, textDocumentProxy.documentID == document else { return putBack() }
            let portion = min(20, left.count)
            for _ in 0..<portion { textDocumentProxy.deleteBackward() }
            left.removeLast(portion)
            guard await shows(left, document) else { return putBack() }
        }
        // Nothing may be left before the caret. / Перед курсором не має лишитися нічого.
        guard let more = await step(-1, document, patience: patience) else { return false }
        if more {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
            _ = await stillReading(document, .milliseconds(patience))
            return putBack()
        }
        return true
    }

    /// Waits until the text before the caret settles on the end of `text`. Where the field shows nothing there
    /// (the edge of a paragraph, the start), the whole patience passes first.
    /// Чекає, доки текст перед курсором не стане кінцем `text`. Де поле нічого не показує (край абзацу,
    /// початок), спершу минає вся пауза.
    private func shows(_ text: String, _ document: UUID?) async -> Bool {
        var last: String?
        var waited = 0
        while waited < patience * 3 {
            guard await stillReading(document, .milliseconds(20)) else { return false }
            waited += 20
            let now = textDocumentProxy.documentContextBeforeInput ?? ""
            if now == last, text.hasSuffix(now), !now.isEmpty || waited >= patience { return true }
            last = now
            // iOS sometimes holds the last deletion back until another operation arrives. A step back and
            // forth pushes it through without changing the text.
            // iOS іноді притримує останнє стирання, доки не прийде наступна операція. Крок назад і вперед
            // проштовхує його, нічого не змінюючи.
            if waited % patience == 0 {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: -1)
                textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
            }
        }
        return false
    }

    /// Gives the field time to answer; false when the user went on typing or left the field.
    /// Дає полю час відповісти; хибне, коли користувач друкує далі або залишив поле.
    private func stillReading(_ document: UUID?, _ pause: Duration) async -> Bool {
        do { try await Task.sleep(for: pause) } catch { return false }
        return visible && touchedKeys.isEmpty && textDocumentProxy.documentID == document
    }

    /// Moves the caret and waits for the field to show it. False: nothing changed; nil: stop.
    /// Пересуває курсор і чекає, доки поле це покаже. False — нічого не змінилося; nil — зупинитися.
    private func step(_ offset: Int, _ document: UUID?, patience: Int) async -> Bool? {
        let proxy = textDocumentProxy
        let old = [proxy.documentContextBeforeInput ?? "", proxy.documentContextAfterInput ?? ""]
        proxy.adjustTextPosition(byCharacterOffset: offset)
        for tick in 1...(patience / 10) {
            guard await stillReading(document, .milliseconds(10)) else { return nil }
            if [textDocumentProxy.documentContextBeforeInput ?? "", textDocumentProxy.documentContextAfterInput ?? ""] != old {
                fieldLag = max(fieldLag, tick * 10)
                // The two sides may arrive one after another. / Два боки можуть оновитися не разом.
                guard await stillReading(document, .milliseconds(30)) else { return nil }
                return true
            }
        }
        return false
    }

    private func caretToEnd(_ document: UUID?) async -> Bool {
        if textDocumentProxy.selectedText?.isEmpty == false { textDocumentProxy.adjustTextPosition(byCharacterOffset: 1) }
        // Nothing after the caret may be only the end of a paragraph, so step over it. Blank lines look all
        // alike, so among them it takes more silent steps in a row to call it the end.
        // Порожньо після курсора буває й у кінці абзацу, тож переступаємо далі. Порожні рядки всі однакові,
        // тому серед них кінцем вважаємо лише більше кроків без змін поспіль.
        var still = 0
        for _ in 0..<400 {
            let after = textDocumentProxy.documentContextAfterInput ?? ""
            guard let moved = await step(max(1, after.utf16.count), document, patience: patience) else { return false }
            still = moved ? 0 : still + 1
            let onBlankLine = textDocumentProxy.documentContextBeforeInput?.last?.isNewline ?? true
            if still >= (onBlankLine ? 6 : 2) { return textDocumentProxy.documentContextAfterInput?.isEmpty != false }
        }
        return false
    }

    private func readWhole(_ document: UUID?) async -> String? {
        guard await caretToEnd(document) else { return nil }
        var text = "", breaks = "", complete = false
        var unseen = 0
        for _ in 0..<800 {
            let proxy = textDocumentProxy
            let before = proxy.documentContextBeforeInput ?? "", after = proxy.documentContextAfterInput ?? ""
            if !before.isEmpty {
                text = before + breaks + text
                breaks = ""
                // Between blank lines the caret moves but nothing on screen of the keyboard changes.
                // Між порожніми рядками курсор рухається, а те, що бачить клавіатура, не змінюється.
                let blank = before.allSatisfy(\.isNewline)
                guard let moved = await step(-before.utf16.count, document, patience: blank ? patience : 1_500),
                      moved || blank else { return nil }
                unseen = moved ? 0 : unseen + 1
                guard unseen < 12 else { return nil }
                continue
            }
            guard let moved = await step(-1, document, patience: patience) else { return nil }
            if moved {
                // A line break is not shown after the caret; any other character is.
                // Розрив рядка після курсора не показується; будь-який інший символ — так.
                text = (textDocumentProxy.documentContextAfterInput?.first.map(String.init) ?? "\n") + breaks + text
                breaks = ""
            } else {
                // No text on either side: a run of blank lines, or the start of the text.
                // Порожньо з обох боків: кілька порожніх рядків або початок тексту.
                if !after.isEmpty || breaks.count >= 4 { complete = true; break }
                breaks += "\n"
            }
        }
        guard complete else { return nil }
        textDocumentProxy.adjustTextPosition(byCharacterOffset: text.utf16.count)
        guard await caretToEnd(document) else { return nil }
        return text
    }

    private func actionsTapped() {
        guard fieldTask == nil else { return }
        if page == .actions { returnToLetters() } else { showActions() }
    }

    /// Everything the keyboard does besides typing, by name. / Усе, що клавіатура вміє, крім набору, — з назвами.
    private func showActions() {
        guard pending == nil, trackpad == nil else { return }
        let proxy = textDocumentProxy
        let hasText = proxy.isSecureTextEntry != true && (proxy.hasText || proxy.documentContextBeforeInput?.isEmpty == false
            || proxy.documentContextAfterInput?.isEmpty == false)
        let tiles: [KeyboardActionsPanel.Tile] = [
            .init(id: "tacet-replace-check", symbol: "arrow.triangle.2.circlepath", title: "Перевірка заміни", isEnabled: hasText) { [weak self] in
                self?.returnToLetters()
                self?.checkReplacing()
            },
            .init(id: "tacet-fix-text", symbol: "wand.and.stars", title: String(localized: "Fix the text"), isEnabled: hasText) { [weak self] in
                self?.returnToLetters()
                self?.fixTapped()
            },
            .init(id: "tacet-clipboard", symbol: "list.clipboard", title: String(localized: "Clipboard")) { [weak self] in self?.showClipboard(dictations: false) },
            .init(id: "tacet-dictations", symbol: "text.bubble", title: String(localized: "Dictation history")) { [weak self] in self?.showClipboard(dictations: true) },
            .init(id: "tacet-settings", symbol: "gearshape", title: String(localized: "Settings")) { [weak self] in self?.showSettings() },
        ]
        let panel = KeyboardActionsPanel(bar: panelBar(trailing: [UIView()]), tiles: tiles, color: Palette.key, tint: Palette.micIdle)
        panel.onTouch = { [weak self] in self?.keyFeedback() }
        show(panel, as: .actions)
    }

    private func stepThroughHistory(back: Bool) {
        guard pending == nil, trackpad == nil, fieldTask == nil, readCheck == nil else { return }
        commitPinyin()
        let proxy = textDocumentProxy
        if proxy.documentID != historyDocument {
            history.clear()
            updateSuggestionVisibility()
            return
        }
        let before = proxy.documentContextBeforeInput ?? ""
        // A message sent with Return empties the field too soon for the usual check.
        // Повідомлення, надіслане клавішею Enter, спорожняє поле зарано для звичайної перевірки.
        history.sync(before: before, hasText: proxy.hasText)
        guard back ? history.canUndo : history.canRedo else {
            updateSuggestionVisibility()
            return
        }
        if let step = back ? history.undoSteps.last : history.redoSteps.last, step.kind == .whole {
            swapHistory(step, back: back)
            return
        }
        let move = proxy.selectedText?.isEmpty != false
            ? (back ? history.undo(before: before, hasText: proxy.hasText) : history.redo(before: before, hasText: proxy.hasText))
            : nil
        guard let move else {
            showError(String(localized: "Put the cursor back where the change was and try again."))
            renderState()
            return
        }
        // A replayed word is not a word being typed: it must not be learned or corrected again.
        // Повернене слово — не слово, яке набирають: його не треба вивчати чи виправляти знову.
        composedText = nil
        composedLetter = nil
        wordErased = false
        let restored = String(move.insert.reversed().prefix(while: \.isLetter).reversed())
        if !restored.isEmpty { rejectedFix = restored }
        // The history already describes the field after this move; it must not be compared with the field
        // before it, or bringing back an emptied text would wipe the history.
        // Журнал уже описує поле після цього кроку; порівняння з полем до нього стерло б журнал.
        lastEdit = .now
        edit(nil) { proxy in
            for _ in 0..<move.erase { proxy.deleteBackward() }
            if !move.insert.isEmpty { proxy.insertText(move.insert) }
        }
        manualShift = false
        refreshAutomaticCase()
        updateSuggestionVisibility()
    }

    @objc private func dictationTapped() {
        guard trackpad == nil, fieldTask == nil, readCheck == nil else { return }
        commitPinyin()
        latestTouch = nil
        clearPreview()
        verticalCursorMove?.cancel()
        guard hasFullAccess else {
            Self.wakeRequest = nil
            showError(String(localized: "Allow Full Access in Settings for dictation."))
            return
        }
        do {
            if pending == nil {
                status = try DictationBridge.status().flatMap { $0.expires > Date() ? $0 : nil }
            }
            if let request = pending, request.inPlace {
                if request.state == .recording { voice.finish() }
            } else if var request = pending, request.state == .recording {
                try DictationBridge.send(.init(session: request.session, request: request.id, action: .stop))
                request.state = .finishing
                request.expires = Date().addingTimeInterval(DictationBridge.processingTimeout(for: request.target))
                pending = request
            } else if pending == nil, let status, status.phase == .ready, status.expires > Date() {
                Self.wakeRequest = nil
                try beginDictation(status, layout: layout)
            } else if pending == nil, status == nil {
                if let grant = inPlaceGrant { try dictateInPlace(grant) } else { try openTacet() }
            } else if pending == nil {
                showError(String(localized: "The previous dictation is finishing."))
            }
            renderState()
        } catch {
            cancelPending()
            showError(error.localizedDescription)
        }
    }

    /// Nil when this dictation must go through the app: switched off, no permission left by the app, or the
    /// microphone recently refused to start here.
    /// Nil, коли це диктування має йти через застосунок: вимкнено, застосунок не лишив дозволу або мікрофон
    /// тут нещодавно не запустився.
    private var inPlaceGrant: DictationBridge.VoiceGrant? {
        guard options.dictatesInPlace, Self.inPlaceRetryAfter < Date() else { return nil }
        return (try? DictationBridge.voiceGrant()) ?? nil
    }

    private func dictateInPlace(_ grant: DictationBridge.VoiceGrant) throws {
        if readsSelectionFirst(then: { [weak self] in self?.dictationTapped() }) { return }
        let field = Field(textDocumentProxy)
        var request = Request(session: UUID(), id: UUID(), field: field)
        request.full = fullText(of: request.field)
        let selection = request.target
        if let selection, SelectionEditLimits.isTooLong(selection) { throw DictationBridge.BridgeError.selectionTooLong }
        request.inPlace = true
        pending = request
        displaySuggestions(nil)
        errorMessage = nil
        keys.isUserInteractionEnabled = false
        let proxy = textDocumentProxy
        let hasText = proxy.hasText || proxy.documentContextBeforeInput?.isEmpty == false || proxy.documentContextAfterInput?.isEmpty == false
        voice.begin(.init(layout: layout, selection: selection, grant: grant, document: proxy.documentID,
                          mayCommand: selection == nil && hasText && layout != .hindi && proxy.isSecureTextEntry != true), in: view)
    }

    private func voiceChanged(_ event: KeyboardVoice.Event) {
        guard let request = pending, request.inPlace else { return }
        switch event {
        case .recording: pending?.state = .recording
        case .processing: pending?.state = .finishing
        case .command(let words):
            pending?.state = .finishing
            guard request.field.document == textDocumentProxy.documentID else {
                pending = nil
                keys.isUserInteractionEnabled = true
                showError(request.changedMessage)
                break
            }
            rewriteWhole(words)
        case .finished(let text, let warning):
            pending = nil
            keys.isUserInteractionEnabled = true
            deliver(text, warning: warning, request: request)
        case .failed(let message):
            pending = nil
            keys.isUserInteractionEnabled = true
            showError(message)
        case .unavailable:
            pending = nil
            keys.isUserInteractionEnabled = true
            Self.inPlaceRetryAfter = Date().addingTimeInterval(600)
            do { try openTacet() } catch { showError(error.localizedDescription) }
        }
        renderState()
    }

    /// Sends the text of the field (or the selection) to the app to be corrected as a whole.
    /// Надсилає текст поля (або виділення) застосунку, щоб виправити його цілком.
    private func fixTapped() {
        guard trackpad == nil, pending == nil, fieldTask == nil, readCheck == nil else { return }
        commitPinyin()
        guard hasFullAccess else {
            showError(String(localized: "Allow Full Access in Settings for dictation."))
            return
        }
        // Only a selection is fixed: around the caret iOS shows no more than a sentence or a paragraph.
        // Виправляється лише виділене: довкола курсора iOS показує не більше речення чи абзацу.
        guard textDocumentProxy.selectedText?.isEmpty == false else {
            let proxy = textDocumentProxy
            if layout != .hindi, proxy.isSecureTextEntry != true, (try? DictationBridge.voiceGrant()) ?? nil != nil,
               proxy.hasText || proxy.documentContextBeforeInput?.isEmpty == false || proxy.documentContextAfterInput?.isEmpty == false {
                rewriteWhole(nil)
                return
            }
            showError(String(localized: "Select the text first: tap in it, then «Select All»."), seconds: 6)
            return
        }
        if readsSelectionFirst(then: { [weak self] in self?.fixTapped() }) { return }
        do {
            let field = Field(textDocumentProxy)
            guard let text = fullText(of: field) ?? field.selection else { return }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if SelectionEditLimits.isTooLong(text) { throw DictationBridge.BridgeError.selectionTooLong }
            // No microphone is involved, so this works here whenever the app has left its permission.
            // Мікрофон тут не потрібен, тож це працює тут завжди, коли застосунок лишив свій дозвіл.
            if let grant = (try? DictationBridge.voiceGrant()) ?? nil {
                var request = Request(session: UUID(), id: UUID(), field: field)
                request.state = .finishing
                request.fixesText = true
                request.full = fullText(of: request.field)
                request.inPlace = true
                pending = request
                displaySuggestions(nil)
                errorMessage = nil
                renderState()
                voice.fix(text, layout: layout, grant: grant)
                return
            }
            status = try DictationBridge.status().flatMap { $0.expires > Date() ? $0 : nil }
            guard let status else {
                try openTacet()
                return
            }
            guard status.phase == .ready else {
                showError(String(localized: "The previous dictation is finishing."))
                renderState()
                return
            }
            var request = Request(session: status.session, id: UUID(), field: field)
            request.state = .finishing
            request.fixesText = true
            request.full = fullText(of: request.field)
            request.expires = Date().addingTimeInterval(DictationBridge.processingTimeout(for: text))
            try DictationBridge.send(.init(session: request.session, request: request.id, action: .fix,
                                          layout: layout, selection: text))
            pending = request
            displaySuggestions(nil)
            errorMessage = nil
            renderState()
        } catch {
            cancelPending()
            showError(error.localizedDescription)
        }
    }

    private func beginDictation(_ status: DictationBridge.Status, layout: KeyboardLayout) throws {
        if readsSelectionFirst(then: { [weak self] in self?.dictationTapped() }) { return }
        var request = Request(session: status.session, id: UUID(), field: Field(textDocumentProxy))
        request.full = fullText(of: request.field)
        let selection = request.target
        if let selection, SelectionEditLimits.isTooLong(selection) {
            throw DictationBridge.BridgeError.selectionTooLong
        }
        try DictationBridge.send(.init(session: request.session, request: request.id, action: .start,
                                      layout: layout, selection: selection))
        pending = request
        displaySuggestions(nil)
        errorMessage = nil
    }

    private func openTacet() throws {
        if let wake = Self.wakeRequest, wake.expires > Date() { return }
        guard let scene = view.window?.windowScene else {
            showError(String(localized: "Open Tacet or use the Action Button to start dictation."))
            return
        }
        let url = try DictationBridge.wakeURL()
        let wake = WakeRequest(field: Field(textDocumentProxy), layout: layout,
                               expires: Date().addingTimeInterval(DictationBridge.wakeTimeout))
        Self.wakeRequest = wake
        // Open only our nonce-protected activation URL through the public scene API.
        // Відкриваємо лише власну адресу активації з одноразовим ключем через відкритий інтерфейс сцени.
        scene.open(url, options: nil) { [weak self] opened in
            guard !opened, Self.wakeRequest?.id == wake.id else { return }
            Self.wakeRequest = nil
            self?.showError(String(localized: "Open Tacet or use the Action Button to start dictation."))
        }
    }

    private func poll() async {
        // While the whole field is walked the caret is ours and nothing else may act. / Під час проходу поля ніщо інше не діє.
        guard visible, fieldTask == nil, readCheck == nil else { return }
        // Not every host reports a caret move (a tap on a word) to the keyboard, so also notice here
        // that the word at the caret is no longer the one the strip shows.
        // Не кожен застосунок повідомляє клавіатурі про рух курсора (дотик до слова), тож і тут
        // помічаємо, що слово біля курсора вже не те, яке показує смуга.
        // Reading the text proxy is a synchronous round trip to the host app. When the host is slow to
        // answer (a busy chat, a long session), every read stalls this thread and the next tap or haptic
        // arrives late, so a slow read doubles the pause before the next one (up to ~1.3 s); a fast read
        // restores the normal 160 ms.
        // Читання текстового посередника — синхронний запит до застосунку-хазяїна. Якщо той відповідає
        // повільно, кожне читання гальмує цей потік, а наступний дотик чи хаптик запізнюється, тож
        // повільне читання подвоює паузу до наступного (до ~1,3 с); швидке повертає звичайні 160 мс.
        if canShowSuggestions, touchedKeys.isEmpty, .now - lastEdit >= .milliseconds(280),
           .now >= proxyCheckAfter {
            let started = ContinuousClock.now
            let look = (before: textDocumentProxy.documentContextBeforeInput, selection: textDocumentProxy.selectedText)
            let cost = ContinuousClock.now - started
            proxyCheckInterval = cost > .milliseconds(12) ? min(proxyCheckInterval * 2, .milliseconds(1_280))
                : .milliseconds(160)
            proxyCheckAfter = .now + proxyCheckInterval
            if let seenField, seenField == look {} else {
                seenField = look
                if look.before != suggestions?.context.field.before || look.selection != suggestions?.context.field.selection {
                    noteActivity()
                    scheduleSuggestions()
                }
            }
        }
        if typingEngine != nil, touchedKeys.isEmpty, .now - lastActivity > Self.hapticRest { discardTypingEngine() }
        if pending == nil, Self.wakeRequest == nil,
           (!touchedKeys.isEmpty || trackpad != nil || deleteRepeat != nil || .now - lastEdit < .milliseconds(280)) {
            return
        }
        guard hasFullAccess else {
            Self.wakeRequest = nil
            if pending != nil { cancelPending() }
            status = nil
            renderState()
            return
        }
        // With no dictation asked for, the status only colours the microphone; reading the shared keychain six
        // times a second for a whole session is wasted work. A tap on the microphone reads it afresh.
        // Без запиту диктування стан лише забарвлює мікрофон; читати спільне сховище шість разів на секунду
        // весь сеанс — марна робота. Дотик до мікрофона читає його заново.
        if pending == nil, Self.wakeRequest == nil {
            guard .now >= statusCheckAfter else {
                // Messages expire by the clock. / Повідомлення зникають за годинником.
                renderState()
                return
            }
            // The app signals every change; this look only catches a lost signal or a session that died.
            // Застосунок сповіщає про кожну зміну; цей погляд лише ловить загублений сигнал чи обірваний сеанс.
            statusCheckAfter = .now + .seconds(5)
        }
        if let pending, pending.inPlace {
            if fieldTask == nil, pending.field != Field(textDocumentProxy) {
                cancelPending()
                showError(pending.changedMessage)
            }
            return
        }
        do {
            let updated = try await Task.detached(priority: .utility) { try DictationBridge.status() }.value
            guard visible, !Task.isCancelled else { return }
            status = updated.flatMap { $0.expires > Date() ? $0 : nil }
            if let wake = Self.wakeRequest {
                if wake.expires <= Date() || wake.field != Field(textDocumentProxy) {
                    Self.wakeRequest = nil
                } else if pending == nil, let status, status.phase == .ready {
                    Self.wakeRequest = nil
                    try beginDictation(status, layout: wake.layout)
                }
            }
            if let request = pending {
                if request.field != Field(textDocumentProxy) {
                    cancelPending()
                    showError(String(localized: "The text field changed. Your dictation is saved in Tacet."))
                } else if request.expires < Date() || status?.session != request.session {
                    cancelPending()
                    showError(String(localized: "The session ended. Start a new session to dictate."))
                } else if let status, status.request == request.id {
                    handle(status, request: request)
                }
            }
        } catch {
            guard visible, !Task.isCancelled else { return }
            let requestedDictation = pending != nil || Self.wakeRequest != nil
            Self.wakeRequest = nil
            cancelPending()
            status = nil
            if requestedDictation {
                showError(error.localizedDescription)
            }
        }
        renderState()
    }

    private func handle(_ status: DictationBridge.Status, request: Request) {
        switch status.phase {
        case .recording:
            if request.state != .finishing { pending?.state = .recording }
            // The app's heartbeat proves the dictation is alive, however long it is.
            // Сигнал застосунку підтверджує, що диктування триває, хоч яке довге.
            pending?.expires = Date().addingTimeInterval(DictationBridge.processingTimeout(for: request.target))
        case .processing:
            pending?.state = .finishing
            pending?.expires = Date().addingTimeInterval(DictationBridge.processingTimeout(for: request.target))
        case .result, .error:
            pending = nil
            try? DictationBridge.send(.init(session: request.session, request: request.id, action: .consume))
            if status.phase == .result, let text = status.text,
               !text.isEmpty || (request.target != nil && !request.fixesText) {
                try? DictationBridge.addDictation(text)
                deliver(text, warning: status.warning, request: request)
            } else {
                showError(status.text ?? String(localized: "Dictation failed. Try again."))
            }
        case .ready:
            break
        }
    }

    private func deliver(_ text: String, warning: String?, request: Request) {
        _ = syncHistory()
        lastEdit = .now
        glided = nil
        // The selection the answer was made for must still be there, or nothing is inserted.
        // Виділення, для якого зроблено відповідь, має бути на місці, інакше нічого не вставляємо.
        if let selection = request.field.selection, !selection.isEmpty, textDocumentProxy.selectedText != selection {
            try? DictationBridge.addDictation(text)
            showError(request.changedMessage)
            return
        }
        // The version before the change. / Версія до зміни.
        try? DictationBridge.addDictation(request.target ?? "")
        var text = text
        if let target = request.target { text = KeyboardSelection.keepingEdges(of: target, in: text) }
        else if !layout.usesPinyin {
            text = KeyboardSpacing.joined(text, before: request.field.before ?? "", after: request.field.after ?? "")
        }
        // Over a selection this is one operation of the field, however long the selection is.
        // Поверх виділення це одна операція поля, хоч яке воно довге.
        if text.isEmpty { textDocumentProxy.deleteBackward() }
        else { textDocumentProxy.insertText(text) }
        remember(.init(removed: request.target ?? "", inserted: text,
                       context: String((request.field.before ?? "").suffix(KeyboardHistory.contextLength))))
        noteEdit()
        manualShift = false
        refreshAutomaticCase()
        scheduleSuggestions()
        if let warning { showError(warning) }
    }

    private func cancelPending() {
        // A walk over the field that is stopped must not leave the keys locked. / Перерваний прохід не лишає клавіші вимкненими.
        if fieldTask != nil {
            fieldTask?.cancel()
            fieldTask = nil
            keys.isUserInteractionEnabled = true
            errorUntil = .distantPast
        }
        if let request = pending {
            pending = nil
            if request.inPlace {
                keys.isUserInteractionEnabled = true
                voice.cancel()
                return
            }
            try? DictationBridge.send(.init(session: request.session, request: request.id, action: .cancel))
        }
    }

    private func showError(_ message: String, seconds: TimeInterval = 6) {
        errorMessage = message
        errorUntil = Date().addingTimeInterval(seconds)
        noteActivity()
        UIAccessibility.post(notification: .announcement, argument: message)
        renderState()
    }

    private func renderState() {
        let state = DictationButtonState(request: pending?.state, hasSession: status != nil,
                                         local: status?.local == true)
        if renderedDictation != state {
            renderedDictation = state
            renderDictationButton(state)
        }
        let message = trackpad != nil
            ? String(localized: "Trackpad · Drag to move the cursor")
            : (errorUntil > Date() ? errorMessage : nil)
        if statusLabel.text != message { statusLabel.text = message }
        let hideStatus = message == nil
        if statusLabel.isHidden != hideStatus { statusLabel.isHidden = hideStatus }
        updateSuggestionVisibility()
    }

    private func renderDictationButton(_ state: DictationButtonState) {
        let title: String
        let symbol: String
        var waiting = false
        switch state.request {
        case .starting:
            title = String(localized: "Starting…")
            symbol = "mic"
            dictationButton.isEnabled = false
            waiting = true
        case .recording:
            title = String(localized: "Stop dictation")
            symbol = "stop.fill"
            dictationButton.isEnabled = true
        case .finishing:
            title = String(localized: "Transcribing…")
            symbol = "waveform"
            dictationButton.isEnabled = false
            waiting = true
        case nil:
            title = String(localized: "Dictate")
            symbol = "mic.fill"
            dictationButton.isEnabled = true
        }
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol,
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        // Keep the icon on the strip's content line while the whole corner stays tappable.
        // Тримаємо значок на лінії вмісту смуги; натискається весь кут.
        let bottom = stripCenter.map { max(0, stripHeight - 3 - 2 * $0) } ?? 0
        config.contentInsets = .init(top: 0, leading: 0, bottom: bottom, trailing: 0)
        config.showsActivityIndicator = waiting
        config.baseForegroundColor = state.request == .recording ? .systemRed : Palette.micIdle
        dictationButton.configuration = config
        // A small dot marks dictation running on the device instead of the cloud.
        // Маленька крапка позначає диктування на пристрої, а не в хмарі.
        if localBadge.superview == nil {
            localBadge.backgroundColor = .systemOrange
            localBadge.layer.cornerRadius = 3
            localBadge.isUserInteractionEnabled = false
            dictationButton.addSubview(localBadge)
        }
        localBadge.isHidden = !state.local
        placeLocalBadge()
        dictationButton.accessibilityValue = state.local ? String(localized: "Tacet Solo") : nil
        dictationButton.accessibilityLabel = title
        dictationButton.accessibilityHint = !state.hasSession
            && inPlaceGrant == nil ? String(localized: "Opens Tacet to enable dictation.") : nil
    }

    // MARK: Held keys

    private func addHeldOptions(_ choices: [String], to button: UIButton) {
        guard !choices.isEmpty else { return }
        let hold = HeldKeyGesture(target: self, action: #selector(keyHeld(_:)))
        hold.choices = choices
        hold.minimumPressDuration = 0.32
        button.addGestureRecognizer(hold)
        button.accessibilityCustomActions = choices.map { choice in
            UIAccessibilityCustomAction(name: choice) { [weak self] _ in self?.insertLetter(choice); return true }
        }
    }

    @objc private func keyHeld(_ gesture: HeldKeyGesture) {
        switch gesture.state {
        case .began:
            guard trackpad == nil, pending == nil, let button = gesture.view else { return }
            clearPreview()
            let capitals = page == .letters && uppercase
            let view = KeyboardHeldKeys(options: gesture.choices.map { capitals ? $0.uppercased() : $0 },
                                        key: button.convert(button.bounds.insetBy(dx: 0, dy: rowPadding), to: self.view),
                                        inside: self.view.bounds, color: Palette.keyPreview, accent: Palette.accent)
            self.view.addSubview(view)
            held = (view, textDocumentProxy.documentID)
            keyFeedback()
        case .changed:
            if held?.view.select(at: gesture.location(in: view).x) == true { keyFeedback() }
        case .ended:
            if let held, held.document == textDocumentProxy.documentID { insertLetter(held.view.options[held.view.selected]) }
            endHeldKey()
        case .cancelled, .failed:
            endHeldKey()
        default:
            break
        }
    }

    private func endHeldKey() {
        held?.view.removeFromSuperview()
        held = nil
    }

    // MARK: Swipes

    /// A sideways sweep of the space bar moves to the next keyboard, a sweep left from delete erases words.
    /// Змах пробілом убік переходить до наступної клавіатури, змах вліво від стирання прибирає слова.
    @objc private func spaceSwept(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .ended, trackpad == nil, pending == nil else { return }
        let moved = gesture.translation(in: view)
        guard abs(moved.x) >= 60, abs(moved.x) > abs(moved.y) * 2 else { return }
        keyFeedback()
        advanceToNextInputMode()
    }

    private static let sweepStep: CGFloat = 34

    @objc private func deleteSwept(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed, trackpad == nil, pending == nil else { return }
        guard gesture.translation(in: view).x <= -Self.sweepStep else { return }
        gesture.setTranslation(CGPoint(x: gesture.translation(in: view).x + Self.sweepStep, y: 0), in: view)
        endDeleteRepeat()
        glided = nil
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        let count = KeyboardDeletion.count(in: before, unit: .word)
        guard count > 0, proxy.selectedText?.isEmpty != false else { return }
        composedText = nil
        composedLetter = nil
        erase(before: before, selected: nil, count: count)
        impact(intensity: Self.repeatIntensity)
        manualShift = false
        refreshAutomaticCase()
    }

    @objc private func glideMoved(_ gesture: GlideGesture) {
        let point = gesture.location(in: keys)
        switch gesture.state {
        case .began:
            glidePoints = gesture.trail + [point]
            clearPreview()
            heldLetters.removeAll()
        case .changed:
            glidePoints.append(point)
            drawGlide()
        case .ended:
            glidePoints.append(point)
            let points = glidePoints
            clearGlide()
            finishGlide(points)
        default:
            clearGlide()
        }
    }

    private func drawGlide() {
        let path = UIBezierPath()
        for (index, point) in glidePoints.suffix(60).enumerated() {
            let place = keys.convert(point, to: view)
            if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glideTrail.path = path.cgPath
        CATransaction.commit()
    }

    private func clearGlide() {
        glidePoints.removeAll()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glideTrail.path = nil
        CATransaction.commit()
    }

    private func finishGlide(_ points: [CGPoint]) {
        guard let first = letterButtons.first?.0, first.bounds.width > 0 else { return }
        let pitch = first.bounds.width + 6, height = first.bounds.height
        func place(_ point: CGPoint) -> KeyboardGlidePath.Point { .init(x: point.x / pitch, y: point.y / height) }
        var centres: [Character: KeyboardGlidePath.Point] = [:]
        for (button, letter) in letterButtons {
            guard let character = letter.text.first else { continue }
            let centre = place(button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: keys))
            centres[character] = centre
            for accent in layout.alternatives(for: character) where centres[accent] == nil { centres[accent] = centre }
        }
        for (button, letter) in letterButtons {
            if let character = letter.text.first { centres[character] = place(button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: keys)) }
        }
        guard let path = KeyboardGlidePath(points: points.map(place), keys: centres) else { return }
        let proxy = textDocumentProxy
        let field = Field(proxy)
        let before = field.before ?? ""
        let previous = before.last.map { !$0.isWhitespace && !$0.isNewline && !"([{«“„\"'’-–—/".contains($0) } == true
        let context = before + (previous ? " " : "")
        let capital = uppercase, shouts = capitalization == .allCharacters
        glideTask?.cancel()
        glideTask = Task { [weak self, lexicon, layout] in
            let words = await lexicon.words(along: path, after: KeyboardWord.precedingWord(in: context),
                                            clause: KeyboardWord.precedingWords(in: context, count: KeyboardWord.clauseLength), layout: layout)
            guard let self, !Task.isCancelled, visible, page == .letters, !words.isEmpty, field == Field(textDocumentProxy) else { return }
            let shown = words.map { shouts ? $0.uppercased() : capital ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
            composedText = nil
            composedLetter = nil
            wordErased = false
            // The word brings its space, so that the next one, swiped or typed, can follow at once
            // (owner, 2026-12-31). Not before text that already has one, or before a mark.
            // Слово приносить свій пробіл, щоб наступне можна було вести чи набирати одразу. Не перед
            // текстом, у якого пробіл уже є, і не перед розділовим знаком.
            let spaced = field.after?.first.map { $0.isLetter || $0.isNumber } != false
            let inserted = (previous ? " " : "") + shown[0] + (spaced ? " " : "")
            edit(.init(inserted: inserted)) { $0.insertText(inserted) }
            if spaced { noteAutomaticSpace(inserted) }
            glided = Glided(word: shown[0], options: Array(shown.dropFirst().prefix(2)), spaced: spaced)
            manualShift = false
            setUppercase(shouts)
        }
    }

    // MARK: Panels

    private func panelBar(trailing: [UIView]) -> UIStackView {
        let alphabet = layout.isCyrillic ? "АБВ" : layout == .hindi ? "अआ" : layout.usesPinyin ? "拼音" : "ABC"
        let back = key(alphabet, isModifier: true) { [weak self] in self?.returnToLetters() }
        back.accessibilityIdentifier = "tacet-panel-back"
        back.widthAnchor.constraint(equalToConstant: 54).isActive = true
        let bar = UIStackView(arrangedSubviews: [back] + trailing)
        bar.spacing = 6
        return bar
    }

    private func show(_ panel: UIView, as page: KeyPage) {
        closePanel()
        commitPinyin()
        self.page = page
        self.panel = panel
        glided = nil
        keys.isHidden = true
        displaySuggestions(nil)
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: keys.topAnchor, constant: rowPadding), panel.leadingAnchor.constraint(equalTo: keys.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: keys.trailingAnchor), panel.bottomAnchor.constraint(equalTo: keys.bottomAnchor, constant: -rowPadding),
        ])
        updateSuggestionVisibility()
    }

    private func closePanel() {
        guard let panel else { return }
        let wasEmoji = page == .emoji
        panel.removeFromSuperview()
        self.panel = nil
        keys.isHidden = false
        page = .letters
        if wasEmoji { prepareVocabulary() }
    }

    private func showEmoji() {
        let delete = key("", symbol: "delete.left", accessibility: String(localized: "Delete"), isModifier: true) { [weak self] in self?.deleteLetter() }
        delete.widthAnchor.constraint(equalToConstant: 54).isActive = true
        // Emoji glyphs take much memory, and a keyboard that passes its limit is closed: give the
        // dictionaries' share back while this page is open.
        // Зображення емодзі займають багато пам'яті, а клавіатуру, що перевищила межу, закривають: доки
        // відкрита ця сторінка, повертаємо частку словників.
        Task { [lexicon] in await lexicon.release() }
        let panel = KeyboardEmojiPanel(bar: panelBar(trailing: [delete]))
        panel.onTouch = { [weak self] in self?.keyFeedback() }
        panel.onPick = { [weak self] text in
            guard let self else { return }
            composedText = nil
            composedLetter = nil
            edit(.init(inserted: text)) { $0.insertText(text) }
        }
        show(panel, as: .emoji)
    }

    private func showClipboard(dictations: Bool) {
        guard hasFullAccess else {
            showError(String(localized: "Allow Full Access in Settings to copy text."))
            return
        }
        let clear = key("", symbol: "trash", accessibility: String(localized: "Clear"), isModifier: true) { [weak self] in
            guard let self else { return }
            if (self.panel as? KeyboardClipboardPanel)?.showsDictations == true {
                var dictations = (try? DictationBridge.dictations()) ?? KeyboardDictations()
                dictations.items.removeAll { !$0.pinned }
                try? DictationBridge.setDictations(dictations)
            } else {
                var clipboard = (try? DictationBridge.clipboard()) ?? KeyboardClipboard()
                clipboard.items.removeAll { !$0.pinned }
                try? DictationBridge.setClipboard(clipboard)
            }
            refreshClipboardPanel()
        }
        clear.widthAnchor.constraint(equalToConstant: 54).isActive = true
        let kinds = UISegmentedControl(items: [String(localized: "Copied"), String(localized: "Dictations")])
        kinds.selectedSegmentIndex = dictations ? 1 : 0
        kinds.accessibilityIdentifier = "tacet-clipboard-kind"
        let panel = KeyboardClipboardPanel(bar: panelBar(trailing: [kinds, clear]))
        kinds.addAction(UIAction { [weak self, weak kinds] _ in
            self?.keyFeedback()
            self?.refreshClipboardPanel(dictations: kinds?.selectedSegmentIndex == 1)
        }, for: .valueChanged)
        panel.onTouch = { [weak self] in self?.keyFeedback() }
        panel.onPick = { [weak self] text in self?.insertFromPanel(text) }
        panel.onPickNew = { [weak self] in self?.insertCopiedText() }
        panel.onChange = { [weak panel] value in
            if panel?.showsDictations == true { try? DictationBridge.setDictations(.init(items: value.items)) }
            else { try? DictationBridge.setClipboard(value) }
        }
        panel.onEnable = { [weak self] in
            guard let self else { return }
            options.clipboardHistory = true
            try? DictationBridge.setKeyboardOptions(options)
            UserDefaults.standard.removeObject(forKey: Self.clipboardCountKey)
            refreshClipboardPanel()
        }
        show(panel, as: .clipboard)
        refreshClipboardPanel(dictations: kinds.selectedSegmentIndex == 1)
    }

    /// The keyboard's switches at hand, without leaving the text; each works at once.
    /// Перемикачі клавіатури під рукою, не виходячи з тексту; кожен діє одразу.
    private func showSettings() {
        func row(_ symbol: String, _ title: String, _ path: WritableKeyPath<KeyboardOptions, Bool>) -> KeyboardSettingsPanel.Row {
            .init(id: symbol, symbol: symbol, title: title, isOn: options[keyPath: path]) { [weak self] value in
                self?.setOption(path, value) ?? false
            }
        }
        var rows: [KeyboardSettingsPanel.Row] = [
            .init(id: "autocorrect", symbol: "checkmark.circle", title: String(localized: "Correct words automatically"),
                  isOn: correctsAutomatically) { [weak self] value in
                do {
                    var settings = try DictationBridge.keyboardDictionarySettings()
                    settings.automaticCorrection = value
                    try DictationBridge.setKeyboardDictionarySettings(settings)
                    self?.correctsAutomatically = value
                    return true
                } catch {
                    self?.showError(error.localizedDescription)
                    return false
                }
            },
        ]
        if !layout.usesPinyin { rows.append(row("space", String(localized: "Space after punctuation"), \.smartSpacing)) }
        if layout != .hindi {
            if !layout.usesPinyin { rows.append(row("scribble", String(localized: "Swipe typing"), \.glide)) }
            rows.append(row("character.textbox", String(localized: "Symbols on held letters"), \.symbols))
            rows.append(row("textformat.123", String(localized: "Number row"), \.numberRow))
        }
        if !KeyboardOptions.companions(of: layout, among: KeyboardLayout.allCases).isEmpty {
            rows.append(row("globe", String(localized: "Mix my languages"), \.mixesLanguages))
        }
        rows.append(row("list.clipboard", String(localized: "Clipboard history"), \.clipboardHistory))
        rows.append(row("mic", String(localized: "Dictate without opening Tacet"), \.dictatesInPlace))
        let panel = KeyboardSettingsPanel(bar: panelBar(trailing: [UIView()]), rows: rows)
        panel.onTouch = { [weak self] in self?.keyFeedback() }
        show(panel, as: .settings)
    }

    /// Changes one switch over the latest saved ones: the app may have changed another meanwhile.
    /// Змінює один перемикач поверх останніх збережених: інший міг тим часом змінити застосунок.
    private func setOption(_ path: WritableKeyPath<KeyboardOptions, Bool>, _ value: Bool) -> Bool {
        do {
            var next = try DictationBridge.keyboardOptions()
            next[keyPath: path] = value
            try DictationBridge.setKeyboardOptions(next)
            options = next
        } catch {
            showError(error.localizedDescription)
            return false
        }
        if path == \.clipboardHistory {
            if value { UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: Self.clipboardCountKey) }
            else { DictationBridge.clearClipboard() }
        }
        if path == \.mixesLanguages { prepareVocabulary() }
        if path == \.dictatesInPlace { Self.inPlaceRetryAfter = .distantPast }
        view.setNeedsLayout()
        return true
    }

    private func refreshClipboardPanel(dictations: Bool? = nil) {
        guard let panel = panel as? KeyboardClipboardPanel else { return }
        if dictations ?? panel.showsDictations {
            panel.show(.init(items: (try? DictationBridge.dictations())?.items ?? []), enabled: true, dictations: true)
        } else {
            panel.show((try? DictationBridge.clipboard()) ?? KeyboardClipboard(), enabled: options.clipboardHistory, hasNew: hasNewCopiedText)
        }
    }

    /// Something was copied that the keyboard has not taken yet. Asks only for the count and the kind of
    /// content: neither makes iOS show its permission alert.
    /// Скопійовано щось, чого клавіатура ще не взяла. Питає лише лічильник і вид вмісту: ні те, ні інше не
    /// викликає вікна дозволу iOS.
    private var hasNewCopiedText: Bool {
        guard options.clipboardHistory, hasFullAccess else { return false }
        let board = UIPasteboard.general
        return UserDefaults.standard.object(forKey: Self.clipboardCountKey) as? Int != board.changeCount && board.hasStrings
            && !board.contains(pasteboardTypes: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"])
    }

    /// The only place that reads the pasteboard, and only after a tap: iOS asks for permission at that moment.
    /// It used to be read whenever the keyboard opened, and the alert came up with nothing to paste (owner,
    /// 2026-12-31). The read waits for the answer, so it stays off the main thread.
    /// Єдине місце, що читає буфер, і лише після дотику: саме тоді iOS питає дозволу. Раніше буфер читався
    /// при кожному відкритті клавіатури, і вікно з'являлося, хоча нічого не вставляли. Читання чекає на
    /// відповідь, тож не йде в головному потоці.
    private func insertCopiedText() {
        guard hasNewCopiedText, clipboardRead == nil else { return }
        let count = UIPasteboard.general.changeCount
        let document = textDocumentProxy.documentID
        clipboardRead = Task { [weak self] in
            let text = await Task.detached(priority: .userInitiated) { UIPasteboard.general.string }.value
            guard let self else { return }
            clipboardRead = nil
            guard !Task.isCancelled else { return }
            guard let text, !text.isEmpty else {
                showError(String(localized: "iOS did not allow pasting."))
                return
            }
            UserDefaults.standard.set(count, forKey: Self.clipboardCountKey)
            var clipboard = (try? DictationBridge.clipboard()) ?? KeyboardClipboard()
            clipboard.add(text)
            try? DictationBridge.setClipboard(clipboard)
            guard visible, page == .clipboard, textDocumentProxy.documentID == document else { return }
            insertFromPanel(text)
        }
    }

    private func insertFromPanel(_ text: String) {
        composedText = nil
        composedLetter = nil
        edit(.init(inserted: text)) { $0.insertText(text) }
        returnToLetters()
    }
}

extension KeyboardController: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        guard trackpad == nil, held == nil, pending == nil else { return false }
        guard pan === glideGesture else { return true }
        guard options.glide, page == .letters, !layout.usesPinyin, layout != .hindi, textDocumentProxy.isSecureTextEntry != true,
              let first = letterButtons.first?.0 else { return false }
        // Only from a letter key. / Лише з літерної клавіші.
        guard let start = glideGesture?.trail.first else { return false }
        return letterButtons.contains { $0.0.convert($0.0.bounds.insetBy(dx: -3, dy: 0), to: keys).contains(start) }
            && first.bounds.width > 0
    }
}

private final class HeldKeyGesture: UILongPressGestureRecognizer {
    var choices: [String] = []
}

/// Begins only when the finger has gone most of a key away: a tap that slips stays a tap.
/// Починається, лише коли палець відійшов майже на клавішу: дотик, що зсунувся, лишається дотиком.
private final class GlideGesture: UIPanGestureRecognizer {
    static let threshold: CGFloat = 30
    /// The path before the gesture began, in the coordinates of its view.
    private(set) var trail: [CGPoint] = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if trail.isEmpty, let touch = touches.first { trail = [touch.location(in: view)] }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let first = trail.first, let touch = touches.first {
            let point = touch.location(in: view)
            trail.append(point)
            guard hypot(point.x - first.x, point.y - first.y) >= Self.threshold else { return }
        }
        super.touchesMoved(touches, with: event)
    }

    override func reset() {
        super.reset()
        trail = []
    }
}
