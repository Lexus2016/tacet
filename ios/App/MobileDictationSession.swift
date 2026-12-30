import AVFoundation
import SwiftUI

/// Keep the setting bounded even if an old or malformed preference is present.
/// Обмежуємо налаштування дозволеними значеннями навіть за хибно збережених даних.
enum MobileSessionDuration {
    static let choices = [15, 30, 60]
    static let defaultMinutes = 60

    static func validated(_ minutes: Int) -> Int {
        choices.contains(minutes) ? minutes : defaultMinutes
    }

    static func minutes(in defaults: UserDefaults = .standard) -> Int {
        validated(defaults.integer(forKey: MobilePreferences.sessionDurationMinutes))
    }
}

@MainActor
final class MobileDictationSession: ObservableObject {
    static let shared = MobileDictationSession()
    static var duration: Int { MobileSessionDuration.minutes() * 60 }

    @Published private(set) var deadline: Date?
    @Published private(set) var working = false
    @Published private(set) var message: String?
    @Published private(set) var needsSignIn = false
    /// The latest finished dictation, for the first-run tour. / Останнє завершене диктування, для знайомства.
    @Published private(set) var delivery: DictationDelivery?

    private let audio = SessionAudio()
    private var session: UUID?
    private var currentRequest: UUID?
    private var phase: DictationBridge.Status.Phase = .ready
    private var text: String?
    private var warning: String?
    private var localNotice = LocalFallbackNotice()
    private var modelUnload: Task<Void, Never>?
    private var requestLayout: KeyboardLayout?
    private var requestSelection: String?
    private var phaseUntil = Date.distantFuture
    private var lastNonce: UUID?
    private var lastPublish = Date.distantPast
    private var bridgeFailures = 0
    private var inputFailures = 0
    private let saved = MobileSavedDictations.shared
    private var timer: Task<Void, Never>?
    private var recognition: Task<Void, Never>?

    /// A deliberate duration change restarts an active countdown without arming an idle microphone.
    /// Явна зміна тривалості оновлює активний відлік, але не вмикає неактивний мікрофон.
    func refreshDuration() {
        guard session != nil, deadline != nil else { return }
        deadline = Date().addingTimeInterval(TimeInterval(Self.duration))
        do { try publish() } catch { end(message: error.localizedDescription) }
    }

    @discardableResult
    func enableConfigured() async -> Bool {
        if session != nil { return true }
        guard !working else { return false }
        working = true
        message = nil
        needsSignIn = false
        defer { working = false }
        do {
            guard MobileGateway.isProvisioned else { throw MobileDictationError.gatewayNotProvisioned }
            // Nothing leaves the device before the user has agreed. / До згоди користувача з пристрою нічого не йде.
            guard MobileConsent.isGiven else { throw MobileDictationError.consentRequired }
            guard await AVAudioApplication.requestRecordPermission() else {
                throw MobileDictationError.microphoneDenied
            }
            try audio.arm()
            session = UUID()
            deadline = Date().addingTimeInterval(TimeInterval(Self.duration))
            try publish()
            prewarmOnDeviceModelIfLikelyNeeded()
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
                    guard let self else { return }
                    await tick()
                }
            }
            return true
        } catch {
            end(message: error.localizedDescription)
            needsSignIn = MobileGateway.requiresSignIn(error)
            return false
        }
    }

    func end(message: String? = nil) {
        timer?.cancel()
        timer = nil
        saveUnfinishedRecording()
        recognition?.cancel()
        recognition = nil
        if session != nil || audio.isRunning { audio.disarm() }
        DictationBridge.clearStatus()
        deadline = nil
        session = nil
        lastNonce = nil
        setReady()
        self.message = message
    }

    /// The keyboard, the lock screen or a phone call ended a dictation the user did not finish.
    /// What was said is kept and transcribed inside the app.
    /// Клавіатура, екран блокування чи дзвінок обірвали незавершене диктування. Сказане зберігаємо й
    /// розпізнаємо в самому застосунку.
    private func saveUnfinishedRecording() {
        if phase == .result, let text {
            // Ready, but the field it was meant for is gone. / Готово, але поля, для якого його сказано, вже немає.
            saved.keep(text: text)
            return
        }
        guard phase == .recording else { return }
        let recording = audio.finish()
        guard recording.duration >= 1 else { return }
        let language = MobileOnboarding.isRunning ? nil : LanguagePolicy.normalize(requestLayout?.speechLocale)
        // The session is ending and the phone may be locking: ask for time to finish.
        // Сесія завершується, а телефон, можливо, блокується: просимо час, щоб закінчити.
        let time = UIApplication.shared.beginBackgroundTask(withName: "Save dictation")
        Task { [saved] in
            defer { UIApplication.shared.endBackgroundTask(time) }
            guard let clip = try? await Task.detached(priority: .userInitiated, operation: { try recording.makeClip() }).value,
                  let item = saved.keep(clip, language: language) else { return }
            await saved.transcribe(item)
        }
    }

    private func setReady() {
        phase = .ready
        phaseUntil = .distantFuture
        currentRequest = nil
        requestLayout = nil
        requestSelection = nil
        text = nil
        warning = nil
        lastPublish = .distantPast
    }

    private func tick() async {
        guard let deadline, let session else { return }
        if audio.isRunning || audio.reconnect() {
            inputFailures = 0
        } else {
            // A changed microphone takes a moment to appear. / Змінений мікрофон з'являється не одразу.
            inputFailures += 1
            guard inputFailures >= 15 else { return }
            end(message: String(localized: "The session ended. Start a new session to dictate."))
            return
        }
        if Date() >= deadline, phase == .ready {
            end(message: String(localized: "The session ended. Start a new session to dictate."))
            return
        }
        do {
            let command = try await Task.detached(priority: .userInitiated) { try DictationBridge.command() }.value
            guard !Task.isCancelled, self.session == session else { return }
            bridgeFailures = 0
            let now = Date()
            if let command, command.session == session,
               command.action != .start || now < deadline,
               command.nonce != lastNonce, abs(now.timeIntervalSince(command.time)) < 4 {
                lastNonce = command.nonce
                handle(command)
            }
            // A dictation in progress may outlast the session; the session ends right after it.
            // Розпочате диктування може тривати довше за сесію; сесія завершиться одразу після нього.
            if now >= phaseUntil {
                switch phase {
                case .recording: finishRecording()
                case .result:
                    // Nobody took the text: the keyboard is gone. / Тексту ніхто не забрав: клавіатури вже немає.
                    if let text { saved.keep(text: text) }
                    setReady()
                case .error: setReady()
                case .ready, .processing: break
                }
            }
            if now >= deadline, phase == .ready {
                end(message: String(localized: "The session ended. Start a new session to dictate."))
                return
            }
            if now.timeIntervalSince(lastPublish) >= 0.8 { try publish() }
        } catch {
            guard !Task.isCancelled, self.session == session else { return }
            // One failed Keychain call must not end the session. / Один збій Keychain не має завершувати сесію.
            bridgeFailures += 1
            if bridgeFailures >= 20 { end(message: error.localizedDescription) }
        }
    }

    /// What the model is told to do with a whole text sent by the keyboard's «fix the text» button.
    /// Що модель має зробити з цілим текстом, надісланим кнопкою «виправити текст».
    static let fixInstruction = """
    Fix the spelling, typos, grammar and punctuation of the selected text and tidy its formatting: capital \
    letters, spaces, line breaks and lists. Keep the language, the meaning, the wording and the tone. \
    Do not shorten, expand or answer it.
    """
    /// The keyboard the button was pressed on decides the language of the result (owner, 2026-12-30):
    /// a text in another language is corrected and translated into it.
    /// Мову результату визначає клавіатура, на якій натиснули кнопку: текст іншою мовою виправляється
    /// й перекладається на неї.
    static func fixInstruction(for layout: KeyboardLayout?) -> String {
        let names: [KeyboardLayout: String] = [
            .english: "English", .ukrainian: "Ukrainian", .german: "German", .spanish: "Spanish", .french: "French",
            .italian: "Italian", .polish: "Polish", .portuguese: "Portuguese", .russian: "Russian", .czech: "Czech",
            .chinesePinyin: "Simplified Chinese", .hindi: "Hindi", .dutch: "Dutch", .swedish: "Swedish",
        ]
        guard let layout, let name = names[layout] else { return fixInstruction + " Do not translate it." }
        return fixInstruction + " The result must be in \(name): if the text is in another language, translate it "
            + "into natural \(name); if it is already in \(name), do not translate it."
    }
    /// Paid plans only (owner, 2026-12-30); the answer is remembered for ten minutes.
    /// Лише платні тарифи; відповідь пам'ятаємо десять хвилин.
    private var paidUntil = Date.distantPast

    private func fixText(_ text: String, layout: KeyboardLayout?, request: UUID) {
        modelUnload?.cancel()
        phase = .processing
        phaseUntil = .distantFuture
        lastPublish = .distantPast
        recognition = Task {
            do {
                if paidUntil < Date() {
                    let plan = try await AccountPlansClient.request()
                    guard plan.plan != "free", plan.plan != "paused" else {
                        complete(request: request, phase: .error,
                                 text: String(localized: "Fixing a whole text is part of paid plans. Open Tacet to choose a plan."))
                        return
                    }
                    paidUntil = Date().addingTimeInterval(600)
                }
                try Task.checkCancellation()
                let fixed = try await MobileTextOutput().editSelection(text, instruction: Self.fixInstruction(for: layout))
                if fixed == text.trimmingCharacters(in: .whitespacesAndNewlines) {
                    complete(request: request, phase: .error, text: String(localized: "No mistakes found in the text."))
                } else {
                    complete(request: request, phase: .result, text: fixed)
                }
            } catch {
                guard !Task.isCancelled, currentRequest == request else { return }
                if MobileGateway.requiresSignIn(error) {
                    end(message: error.localizedDescription)
                    needsSignIn = true
                    return
                }
                complete(request: request, phase: .error, text: error.localizedDescription)
            }
        }
    }

    private func handle(_ command: DictationBridge.Command) {
        if command.action == .fix, phase == .ready {
            currentRequest = command.request
            requestLayout = command.layout
            requestSelection = nil
            guard let text = command.selection, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                complete(request: command.request, phase: .error, text: String(localized: "No mistakes found in the text."))
                return
            }
            guard !SelectionEditLimits.isTooLong(text) else {
                complete(request: command.request, phase: .error, text: DictationBridge.BridgeError.selectionTooLong.localizedDescription)
                return
            }
            fixText(text, layout: command.layout, request: command.request)
            return
        }
        if command.action == .start, phase == .ready {
            currentRequest = command.request
            requestLayout = command.layout
            requestSelection = command.selection.flatMap { $0.isEmpty ? nil : $0 }
            if let requestSelection, SelectionEditLimits.isTooLong(requestSelection) {
                complete(request: command.request, phase: .error, text: DictationBridge.BridgeError.selectionTooLong.localizedDescription)
                return
            }
            if let layout = command.layout { MobileOnboarding.shared.recordKeyboardUse(layout) }
            audio.begin(since: command.time)
            phase = .recording
            phaseUntil = Date().addingTimeInterval(SessionAudio.longestDictation)
            lastPublish = .distantPast
            return
        }
        guard currentRequest == command.request else { return }
        switch command.action {
        case .stop where phase == .recording:
            finishRecording()
        case .cancel:
            // The keyboard sends this only when it disappears or loses the field, never as a user's choice.
            // Клавіатура надсилає це, лише коли зникає або втрачає поле, а не на вибір користувача.
            saveUnfinishedRecording()
            audio.cancel()
            recognition?.cancel()
            recognition = nil
            setReady()
        case .consume where phase == .result || phase == .error:
            setReady()
        default:
            break
        }
    }

    private func finishRecording() {
        guard let request = currentRequest else { return }
        let recording = audio.finish()
        // Do not let the idle timer drop the model in the middle of this dictation.
        // Не даємо таймеру простою вивантажити модель посеред цього диктування.
        modelUnload?.cancel()
        phase = .processing
        phaseUntil = .distantFuture
        lastPublish = .distantPast
        let layout = requestLayout
        let selection = requestSelection
        let locale = layout?.speechLocale ?? UserDefaults.standard.string(forKey: MobilePreferences.locale)
            ?? MobilePreferences.defaultLocale
        let language = LanguagePolicy.normalize(locale)
        let translatesToLayout = MobileOnboarding.translationEnabled(
            preference: UserDefaults.standard.bool(forKey: MobilePreferences.translateToLayout)
        )
        let target = translatesToLayout ? layout?.rawValue ?? language : nil
        let languageHint = MobileOnboarding.isRunning || target != nil || selection != nil ? nil : language
        recognition = Task {
            // The on-device model can only replace recognition; a later cloud step that fails
            // must not suggest downloading it.
            // Модель на пристрої замінює лише розпізнавання; збій пізнішого хмарного кроку
            // не має пропонувати її завантаження.
            var recognised = false
            var kept: AudioClip?
            var spoken: String?
            // Runs after the catch below, so a text saved there is on disk before the audio goes.
            // Спрацьовує після catch нижче, тож збережений там текст уже на диску, коли зникає аудіо.
            defer { if recognised, let kept { try? FileManager.default.removeItem(at: kept.url) } }
            do {
                let clip = try await Task.detached(priority: .userInitiated) {
                    try recording.makeClip()
                }.value
                kept = clip
                try Task.checkCancellation()
                // With translation on, the layout names the target, so the spoken language is unknown.
                // Коли ввімкнено переклад, розкладка задає цільову мову, тож мова мовлення невідома.
                let transcript = try await MobileRecognition.transcribe(clip, languageHint: languageHint,
                                                                        spokenLanguage: MobileOnboarding.isRunning ? nil : (target == nil ? language : nil))
                recognised = true
                spoken = transcript.text
                UserDefaults.standard.set(transcript.local != nil, forKey: MobilePreferences.lastDictationOnDevice)
                try Task.checkCancellation()
                // The notice counts as shown only when a result actually carries it.
                // Повідомлення вважається показаним лише тоді, коли результат справді його несе.
                let note = localNotice.pending(for: transcript.local)
                let shown: LocalFallback?? = .some(transcript.local)
                if transcript.local != nil {
                    scheduleModelUnload()
                    // On-device results skip every cloud text step.
                    // Результат із пристрою оминає всі хмарні кроки з текстом.
                    if selection != nil {
                        complete(request: request, phase: .error, text: LocalFallback.editsNeedCloud)
                    } else {
                        complete(request: request, phase: .result, text: transcript.text, warning: note, shown: shown,
                                 delivery: .init(text: transcript.text, raw: transcript.text, language: transcript.language))
                    }
                    return
                }
                let output = MobileTextOutput()
                if let selection {
                    let replacement = try await output.editSelection(
                        selection, instruction: transcript.text
                    )
                    // The keyboard replaces the selection with whatever comes back. An answer equal to the
                    // selection would silently drop the selection and change nothing (owner, 2026-12-30), so it
                    // is reported instead and the selection stays.
                    // Клавіатура замінює виділення тим, що повернулося. Відповідь, однакова з виділенням, мовчки
                    // зняла б виділення й нічого не змінила, тож про це повідомляємо, а виділення лишається.
                    if replacement == selection.trimmingCharacters(in: .whitespacesAndNewlines) {
                        throw MobileDictationError.selectionEditFailed
                    }
                    complete(request: request, phase: .result, text: replacement, warning: note, shown: shown,
                             delivery: .init(text: replacement, raw: transcript.text, language: transcript.language, edited: true))
                    return
                }
                let result = await output.prepare(transcript, target: target)
                if Task.isCancelled {
                    // The keyboard left while the text was being corrected. / Клавіатура зникла, поки текст виправлявся.
                    if !saved.keep(text: result.text, language: transcript.language) {
                        saved.keep(clip, language: languageHint)
                    }
                    return
                }
                let source = TextLanguage.source(in: transcript.text, reported: transcript.language)
                complete(request: request, phase: .result, text: result.text,
                         warning: result.translationFailed ? String(localized: "Translation unavailable. The original dictation was inserted.") : note,
                         shown: result.translationFailed ? nil : shown,
                         delivery: .init(text: result.text, raw: transcript.text, language: transcript.language,
                                         translated: target != nil && source != target && !result.translationFailed))
            } catch {
                // Recognition did not happen: keep the recording instead of losing what was said.
                // Розпізнавання не відбулося: зберігаємо запис, а не втрачаємо сказане.
                var isSaved = false
                if !recognised, let kept {
                    if Plausibility.isNoSpeech(error) { try? FileManager.default.removeItem(at: kept.url) }
                    else if let item = saved.keep(kept, language: languageHint) {
                        isSaved = true
                        if Task.isCancelled { Task { [saved] in await saved.transcribe(item) } }
                    }
                }
                guard !Task.isCancelled, currentRequest == request else {
                    if let spoken, !saved.keep(text: spoken), let kept { saved.keep(kept, language: languageHint) }
                    return
                }
                if MobileGateway.requiresSignIn(error) {
                    end(message: error.localizedDescription)
                    needsSignIn = true
                    return
                }
                scheduleModelUnload()
                let reason = recognised ? error.localizedDescription
                    : MobileRecognition.failureMessage(for: error, spokenLanguage: target == nil ? language : nil)
                complete(request: request, phase: .error,
                         text: isSaved ? reason + " " + String(localized: "The recording is saved in Tacet.") : reason)
            }
        }
    }

    /// The first load in a fresh process takes about 18 s on an iPhone 15 Pro (later reloads 0.3 s).
    /// Pay it when the session starts, if the device is offline or the last dictation already ran
    /// on the device, instead of inside the first dictation.
    /// Перше завантаження у свіжому процесі триває близько 18 с на iPhone 15 Pro (наступні — 0,3 с).
    /// Витрачаємо цей час на початку сесії, якщо пристрій без мережі або попереднє диктування вже
    /// йшло на пристрої, а не всередині першого диктування.
    private func prewarmOnDeviceModelIfLikelyNeeded() {
        #if TACET_IOS_TINYASR
        if let mode = TinyASRRecognizer.selectedLanguage, TinyASRRecognizer.shared.isConfigured(for: mode) { return }
        #endif
        guard ParakeetRecognizer.shared.isConfigured(),
              CloudAvailability.shared.blocked() != nil
                || UserDefaults.standard.bool(forKey: MobilePreferences.lastDictationOnDevice) else { return }
        Task {
            try? await ParakeetRecognizer.shared.warmUp()
            scheduleModelUnload()
        }
    }

    /// The on-device model holds about a gigabyte while loaded; free it after a quiet minute.
    /// Завантажена модель на пристрої тримає близько гігабайта; звільняємо її після хвилини тиші.
    private func scheduleModelUnload() {
        modelUnload?.cancel()
        modelUnload = Task {
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            await ParakeetRecognizer.shared.unload()
            #if TACET_IOS_TINYASR
            await TinyASRRecognizer.shared.unload()
            #endif
        }
    }

    private func complete(request: UUID, phase: DictationBridge.Status.Phase, text: String, warning: String? = nil,
                          shown: LocalFallback?? = nil, delivery: DictationDelivery? = nil) {
        guard !Task.isCancelled, currentRequest == request else { return }
        if let delivery { self.delivery = delivery }
        if let shown { localNotice.shown(shown) }
        recognition = nil
        requestSelection = nil
        self.phase = phase
        self.text = text
        self.warning = warning
        phaseUntil = Date().addingTimeInterval(10)
        do { try publish() } catch { end(message: error.localizedDescription) }
    }

    private func publish() throws {
        guard let session, let deadline else { return }
        let now = Date()
        let heartbeat = now.addingTimeInterval(4)
        try DictationBridge.publish(.init(session: session, request: currentRequest, phase: phase,
                                           expires: phase == .ready ? min(deadline, heartbeat) : heartbeat,
                                           text: text, warning: warning, local: localNotice.isLocal ? true : nil))
        lastPublish = now
    }
}
