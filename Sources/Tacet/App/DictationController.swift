import AVFoundation
import AppKit
import Carbon.HIToolbox
import Foundation

@MainActor
final class DictationController: ObservableObject {
    static let shared = DictationController()

    enum Phase: Equatable {
        case idle
        case preparing
        case recording
        case processing
    }

    @Published private(set) var phase: Phase = .idle {
        didSet {
            if oldValue == .recording, phase != .recording {
                backgroundAudio.end()
                limitTask?.cancel()
            }
            if oldValue != phase { updateCancelKey() }
        }
    }
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var hotkeyConflict = false
    /// The chosen key is a lone modifier and macOS has not allowed Accessibility yet.
    /// Обрано окремий модифікатор, а macOS ще не надала дозволу Accessibility.
    @Published private(set) var hotkeyNeedsAccessibility = false
    @Published private(set) var pasteHotkeyAvailable = false
    @Published private(set) var fixHotkeyAvailable = false
    @Published private(set) var statusNote = String(localized: "Ready")
    @Published private(set) var lastFailure: String?

    private let settings = AppSettings.shared
    private let store = HistoryStore.shared
    private let capture = AudioCaptureService()
    private let backgroundAudio = BackgroundAudioDucker()
    private let pipeline = TranscriptionPipeline()
    private let cleanupPipeline = CleanupPipeline()
    private let translator = Translator()
    private var localNotice = LocalFallbackNotice()
    private let selectionEditor = SelectionEditor()
    private let hotkey = HotkeyManager()
    private let pasteHotkey = HotkeyManager(identifier: 2)
    /// Esc, listened to only while a recording is running. / Esc, який слухаємо лише під час запису.
    private let cancelHotkey = HotkeyManager(identifier: 3)
    private let fixHotkey = HotkeyManager(identifier: 4)
    private var pastingLast = false
    /// The paid plan was confirmed; asked again after ten minutes. / Платний тариф підтверджено; питаємо знову за десять хвилин.
    private var paidUntil = Date.distantPast
    private let languageMemory = LanguageMemory()

    /// A recording left running by accident ends here and is transcribed, not thrown away.
    /// Випадково залишений запис закінчується тут і розпізнається, а не викидається.
    private static let longestRecording: Duration = .seconds(20 * 60)
    /// People release the key on the last syllable. / Клавішу відпускають на останньому складі.
    private static let tail: Duration = .milliseconds(120)
    /// Speech this short in which the engine found no words is an accidental press.
    /// Така коротка «мова», у якій рушій не знайшов слів, — випадкове натискання.
    static let accidentalPress: TimeInterval = 1.2

    private var isStarting = false
    private var isStopping = false
    private var startedByHotkey = false
    private var stopTask: Task<Void, Never>?
    private var limitTask: Task<Void, Never>?
    private var housekeeping: Task<Void, Never>?
    private var accessibilityWatch: Task<Void, Never>?
    private var selectionTask: Task<SelectionReader.Selection, Never>?
    /// Finished recordings wait here for their turn, so the next one can start at once and texts
    /// still arrive in the order they were spoken.
    /// Завершені записи чекають тут своєї черги: наступний можна почати одразу, а тексти все одно
    /// надходять у тому порядку, у якому їх сказано.
    private var queueTail: Task<Void, Never>?
    private var queued = 0
    /// A failure that happened while the next recording was already on screen.
    /// Збій, що стався, коли на екрані вже був наступний запис.
    private var holdsAlert = false
    /// Its own words would look like a failure of the dictation that just succeeded.
    /// Її власний текст виглядав би як збій диктування, яке щойно вдалося.
    private var earlierAlert: String? {
        holdsAlert ? String(localized: "An earlier dictation was not inserted. It is in History.") : nil
    }
    /// A dictation interrupted the recovery of an earlier one. / Диктування перервало відновлення попереднього.
    private var resumesRecovery = false
    private var isRecordingHotkey = false
    private var updateRestart = UpdateRestartGate()
    private var noteTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var idleUnloadTask: Task<Void, Never>?
    /// The key was released while the microphone was still starting.
    private var stopRequested = false
    private var didOpenMicrophoneSettings = false
    /// The combination actually registered, which may differ from the stored
    /// one when another app owns it. Formatted for display.
    private(set) var activeHotkey: String = ""
    private var targetFocus: SelectionReader.Focus?

    private init() {
        capture.levelHandler = { [weak self] level in
            DispatchQueue.main.async {
                guard let self, self.phase == .recording, self.settings.showHUD else { return }
                HUDController.shared.updateLevel(level)
            }
        }
        capture.configurationChangeHandler = { [weak self] in
            self?.status(String(localized: "Input device changed, stopping"))
            self?.finishRecording()
        }
        SelectionReader.limitWaiting()
        if !CLIHarness.isRequested { configureHotkey() }
        refreshHistory()

        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        }
    }

    func recoverAtLaunch() {
        adoptOrphanRecordings()
        recoverPendingRecordings(after: .seconds(3), since: 7 * 86_400)
        // Tacet runs for weeks: expired audio must go while it runs, not only at launch.
        // Tacet працює тижнями: прострочене аудіо має зникати й під час роботи, а не лише на старті.
        housekeeping = Task { [weak self] in
            while !Task.isCancelled {
                self?.purgeAudio()
                do { try await Task.sleep(for: .seconds(6 * 3_600)) } catch { return }
            }
        }
    }

    /// The network needs a moment after sleep. / Після сну мережі потрібна мить.
    func recoverAfterWake() {
        recoverPendingRecordings(after: .seconds(8), since: 86_400)
    }

    private func scheduleIdleUnload() {
        idleUnloadTask?.cancel()
        idleUnloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000_000)
            guard !Task.isCancelled, let self, self.phase == .idle else { return }
            await ParakeetRecognizer.shared.unload()
            await TinyASRRecognizer.shared.unload()
        }
    }

    /// Dictations that failed earlier (a killed process, an outage) are retried
    /// on launch instead of waiting for the user to notice them in History.
    /// Older failures are left to the Retry button: repeating them forever would only spend minutes.
    /// Давніші збої лишаємо кнопці «Повторити»: нескінченні повтори лише витрачали б хвилини тарифу.
    private func recoverPendingRecordings(after delay: Duration, since age: TimeInterval) {
        guard settings.hostedGatewayEnabled else { return }
        let cutoff = Date().addingTimeInterval(-age)
        let pending = store.unrecovered().filter { $0.audioPath?.isEmpty == false && $0.createdAt > cutoff }.prefix(100)
        guard !pending.isEmpty else { return }

        // The quiet retry would transcribe the same recording a second time.
        // Тихий повтор розпізнав би той самий запис удруге.
        retryTask?.cancel()
        retryTask = nil
        recoveryTask?.cancel()
        recoveryTask = Task {
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            var recovered = false
            defer {
                if !Task.isCancelled { recoveryTask = nil }
                if recovered { announceRecovery() }
            }

            for entry in pending {
                guard !Task.isCancelled,
                      phase == .idle,
                      settings.hostedGatewayEnabled,
                      !updateRestart.isRestarting,
                      let url = entry.audioURL
                else { break }
                guard FileManager.default.fileExists(atPath: url.path),
                      let clip = try? AudioClip.load(url: url)
                else { continue }

                // A silent recording is nothing to recover: drop it and clear
                // the pending badge instead of retrying it forever.
                if clip.isSilent || clip.peak < 0.01 {
                    _ = store.delete(id: entry.id)
                    AudioStore.delete(path: url.path)
                    refreshHistory()
                    continue
                }

                await process(clip: clip,
                              existingEntryID: entry.id,
                              allowPaste: false,
                              allowClipboard: false,
                              autoRetry: false,
                              inBackground: true)
                if store.entry(id: entry.id)?.status == .ok { recovered = true }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    /// A saved recording became text on its own: say where it is.
    /// Збережений запис сам став текстом: кажемо, де його шукати.
    private func announceRecovery() {
        guard phase == .idle else { return }
        let text = pasteHotkeyAvailable
            ? String(localized: "A saved dictation is ready. Press \(Self.pasteShortcut) to insert it.")
            : String(localized: "A saved dictation is ready in History.")
        status(text)
        if settings.showHUD { HUDController.shared.finish(notice: text) }
    }

    /// A recording written to disk with no history row means the app died
    /// between capture and transcription. Adopt it instead of leaving an
    /// invisible file behind.
    private func adoptOrphanRecordings() {
        let known = store.knownAudioPaths()
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        for url in AudioStore.recentRecordings(modifiedAfter: cutoff) where !known.contains(url.path) {
            _ = store.insert(text: "",
                             rawText: nil,
                             engine: nil,
                             language: nil,
                             duration: AudioStore.duration(of: url),
                             latency: 0,
                             appName: nil,
                             audioPath: url.path,
                             status: .unrecovered,
                             cleanupEngine: nil)
        }
    }

    // MARK: Hotkey

    func setHotkeyRecording(_ recording: Bool) {
        isRecordingHotkey = recording
        if recording {
            hotkey.unregister()
            pasteHotkey.unregister()
            fixHotkey.unregister()
        } else {
            configureHotkey()
        }
    }

    func configureHotkey() {
        guard !isRecordingHotkey else { return }
        accessibilityWatch?.cancel()
        accessibilityWatch = nil
        hotkeyNeedsAccessibility = false
        pasteHotkey.unregister()
        fixHotkey.unregister()
        defer {
            fixHotkey.onPress = { [weak self] in self?.fixText() }
            fixHotkeyAvailable = fixHotkey.register(keyCode: UInt32(kVK_ANSI_F),
                                                    modifiers: UInt32(controlKey | optionKey | cmdKey))
            pasteHotkey.onPress = { [weak self] in self?.pasteLast() }
            pasteHotkeyAvailable = pasteHotkey.register(keyCode: UInt32(kVK_ANSI_V),
                                                       modifiers: UInt32(controlKey | optionKey | cmdKey))
        }
        hotkey.onPress = { [weak self] in self?.hotkeyPressed() }
        hotkey.onRelease = { [weak self] in self?.hotkeyReleased() }
        hotkey.onCancel = { [weak self] in self?.cancelModifierPress() }
        hotkey.togglesOnModifierRelease = { [weak self] in self?.settings.hotkeyMode == "toggle" }

        // A single modifier is monitored through flagsChanged.
        // Окрему клавішу-модифікатор відстежуємо через flagsChanged.
        if isModifierOnlyHotkey {
            let flags = HotkeyFormat.eventFlags(from: settings.hotkeyModifiers)
            if hotkey.registerModifierOnly(flags, keyCode: settings.hotkeyKeyCode) {
                activeHotkey = HotkeyFormat.title(keyCode: settings.hotkeyKeyCode,
                                                  modifiers: settings.hotkeyModifiers,
                                                  label: "")
                hotkeyConflict = false
                status(hotkeyHint)
            } else {
                activeHotkey = ""
                hotkeyConflict = false
                hotkeyNeedsAccessibility = true
                status(hotkeyHint)
                watchForAccessibility()
            }
            return
        }

        let preferred = HotkeyFormat.title(keyCode: settings.hotkeyKeyCode,
                                           modifiers: settings.hotkeyModifiers,
                                           label: settings.hotkeyLabel)

        if hotkey.register(keyCode: UInt32(settings.hotkeyKeyCode),
                           modifiers: UInt32(settings.hotkeyModifiers)) {
            activeHotkey = preferred
            hotkeyConflict = false
            NSLog("Tacet: hotkey %@ registered", preferred)
            return
        }
        NSLog("Tacet: hotkey %@ is taken (eventHotKeyExistsErr)", preferred)

        // The chosen combination is owned by another app. Find a free one
        // instead of leaving the app without a way to start dictation.
        for preset in HotkeyPreset.allCases {
            if hotkey.register(keyCode: preset.keyCode, modifiers: preset.modifiers) {
                activeHotkey = preset.title
                hotkeyConflict = false
                status(String(localized: "\(preferred) is taken, using \(preset.title)"))
                return
            }
        }

        activeHotkey = ""
        hotkeyConflict = true
        status(hotkeyHint)
    }

    /// The permission is granted in System Settings, usually with no Tacet window open, and macOS
    /// does not announce it. Without this the key stayed dead until the next launch.
    /// Дозвіл надають у Системних параметрах, зазвичай без жодного вікна Tacet, і macOS про це не
    /// сповіщає. Без цієї перевірки клавіша мовчала до наступного запуску.
    private func watchForAccessibility() {
        accessibilityWatch = Task { [weak self] in
            while !TextInserter.isAccessibilityTrusted() {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            self?.configureHotkey()
        }
    }

    private func updateCancelKey() {
        guard phase == .preparing || phase == .recording else {
            cancelHotkey.unregister()
            return
        }
        guard !cancelHotkey.isRegistered else { return }
        cancelHotkey.onPress = { [weak self] in self?.cancelRecording() }
        // While the hotkey is held, Esc arrives together with its modifiers.
        // Поки клавішу тримають, Esc надходить разом із її модифікаторами.
        let held = startedByHotkey && settings.hotkeyMode == "hold" ? settings.hotkeyModifiers : 0
        cancelHotkey.register(keyCode: UInt32(kVK_Escape), modifiers: UInt32(held))
    }

    private func hotkeyPressed() {
        guard !isRecordingHotkey else { return }

        if settings.hotkeyMode == "hold" {
            if isStopping { finishRecording() }
            if phase == .idle || phase == .processing { startRecording(byHotkey: true) }
        } else {
            toggle(byHotkey: true)
        }
    }

    private func hotkeyReleased() {
        guard settings.hotkeyMode == "hold" else { return }

        if phase == .preparing {
            stopRequested = true
            return
        }
        guard phase == .recording else { return }
        stopRecording()
    }

    /// The modifier was only part of a shortcut (Command-C): throw the empty
    /// recording away without a sound or a message.
    private func cancelModifierPress() {
        if phase == .preparing {
            stopRequested = true
            return
        }
        guard phase == .recording else { return }
        discardRecording(note: String(localized: "Ready"))
    }

    func toggle(byHotkey: Bool = false) {
        if isStopping { finishRecording() }
        if phase == .recording {
            stopRecording()
        } else if phase == .preparing {
            stopRequested = true
        } else {
            startRecording(byHotkey: byHotkey)
        }
    }

    // MARK: Recording

    func startRecording(byHotkey: Bool = false) {
        guard phase == .idle || phase == .processing, !isStarting, !updateRestart.isRestarting else { return }
        if let issue = settings.gatewayActivationIssue {
            lastFailure = issue
            status(issue)
            if settings.showHUD { HUDController.shared.finish(error: issue) }
            AppWindows.shared.showSettings()
            return
        }
        // Until the first-run tour is finished, dictation works only inside it.
        // Доки знайомство не пройдено, диктування працює лише всередині нього.
        if Onboarding.shared.blocksDictation {
            AppWindows.shared.showOnboarding()
            return
        }
        Onboarding.shared.recordingStarted()
        isStarting = true
        stopRequested = false
        startedByHotkey = byHotkey
        let startingApp = NSWorkspace.shared.frontmostApplication
        targetFocus = nil
        selectionTask = nil

        // The indicator appears immediately; the engine is still starting.
        phase = .preparing
        if settings.showHUD { HUDController.shared.showPreparing() }

        // The microphone always wins over background recovery and model
        // housekeeping.
        if recoveryTask != nil || retryTask != nil { resumesRecovery = true }
        recoveryTask?.cancel()
        recoveryTask = nil
        retryTask?.cancel()
        retryTask = nil
        idleUnloadTask?.cancel()
        idleUnloadTask = nil

        Task {
            defer { isStarting = false }

            guard await ensureMicrophone() else {
                handleBlockedMicrophone()
                return
            }

            // Pressing dictation means the user wants the microphone: clear a system mute left by
            // a screen recording instead of recording silence.
            // Натискання диктування означає, що мікрофон потрібен: знімаємо системне «без звуку»,
            // яке лишив запис екрана, замість запису тиші.
            if InputMute.clearOnDefaultInput() {
                status(String(localized: "The microphone was muted in macOS — Tacet turned it on"))
            }

            if stopRequested {
                stopRequested = false
                rest()
                return
            }

            do {
                // The microphone comes first: people speak the moment they press, and reading the
                // selection can take half a second in some apps.
                // Спершу мікрофон: люди говорять одразу після натискання, а читання виділення в
                // деяких застосунках триває пів секунди.
                try capture.start()
                if settings.quietBackgroundAudio { backgroundAudio.begin() }
                phase = .recording
                lastFailure = nil
                status(String(localized: "Recording…"))
                if settings.playSounds { SoundService.shared.play(.start, style: settings.soundStyle) }
                if settings.showHUD { HUDController.shared.showRecording() }
                limitTask = Task { [weak self] in
                    do { try await Task.sleep(for: Self.longestRecording) } catch { return }
                    self?.stopRecording()
                }
            } catch {
                lastFailure = error.localizedDescription
                status(error.localizedDescription)
                rest(alert: error.localizedDescription)
                return
            }

            if Onboarding.shared.isPracticing {
                // Inside the tour the practice field is the target; read its selection from the
                // text view itself, not through Accessibility pointed at our own process.
                // Усередині знайомства ціль — тренувальне поле; його виділення читаємо з самого
                // текстового поля, а не через Accessibility, спрямований на власний процес.
                if settings.selectionEditing {
                    let selection = Self.practiceFieldSelection()
                    selectionTask = Task { selection }
                }
            } else {
                targetFocus = startingApp.flatMap { SelectionReader.Focus(for: $0) }
                if settings.selectionEditing, TextInserter.isAccessibilityTrusted(), let targetFocus {
                    selectionTask = Task { await SelectionReader.read(in: targetFocus) }
                }
            }

            if stopRequested {
                stopRequested = false
                stopRecording()
            }
        }
    }

    /// Keeps the microphone open for a moment longer, so the last sound of a word is not cut off.
    /// Ще мить тримає мікрофон відкритим, щоб не обрізати останній звук слова.
    func stopRecording() {
        guard phase == .recording, !isStopping else { return }
        isStopping = true
        stopTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.tail) } catch { return }
            self?.finishRecording()
        }
    }

    private func finishRecording() {
        guard phase == .recording else { return }
        endStopping()
        backgroundAudio.end()

        let result: AudioCaptureService.Result
        do {
            guard let captured = try capture.stop() else {
                status(String(localized: "Ready"))
                rest()
                return
            }
            result = captured
        } catch AudioCaptureService.CaptureError.tooShort {
            // A brushed key is not a failure. / Зачеплена клавіша — не збій.
            status(String(localized: "No speech detected"))
            rest()
            return
        } catch {
            lastFailure = error.localizedDescription
            status(error.localizedDescription)
            rest(alert: error.localizedDescription)
            return
        }

        let clip = AudioClip(url: result.url, duration: result.duration, samples: result.samples)

        // Digital silence means the system is blocking the microphone: the
        // engine runs and delivers zeros, so "no speech" would be a lie.
        if result.peak == 0, result.rms == 0 {
            AudioStore.delete(path: result.url.path)
            // Muted during the recording: unmute and ask for one more try, not for permissions.
            // Звук вимкнули під час запису: вмикаємо й просимо повторити, а не дозволів.
            if InputMute.clearOnDefaultInput() {
                handleUnmutedMicrophone()
                return
            }
            handleBlockedMicrophone()
            return
        }

        if result.rms < 0.0016, result.peak < 0.01 {
            AudioStore.delete(path: result.url.path)
            status(String(localized: "No speech detected"))
            rest()
            return
        }

        let focus = targetFocus
        let selection = selectionTask
        enqueue { [self] in
            await process(clip: clip,
                          existingEntryID: nil,
                          allowPaste: true,
                          allowClipboard: true,
                          autoRetry: true,
                          focus: focus,
                          selection: await selection?.value ?? .none)
        }
        status(String(localized: "Transcribing…"))
        rest()
    }

    func cancelRecording() {
        if phase == .preparing {
            stopRequested = true
            return
        }
        discardRecording(note: String(localized: "Cancelled"))
    }

    private func discardRecording(note: String) {
        guard phase == .recording else { return }
        endStopping()
        backgroundAudio.end()
        capture.cancel()
        status(note)
        rest()
    }

    private func endStopping() {
        isStopping = false
        stopTask?.cancel()
        stopTask = nil
    }

    // MARK: Queue

    private func enqueue(_ work: @escaping () async -> Void) {
        queued += 1
        let previous = queueTail
        queueTail = Task { [weak self] in
            await previous?.value
            await work()
            guard let self else { return }
            queued -= 1
            if queued == 0 { queueTail = nil }
            if phase == .processing { rest() }
        }
    }

    /// The recorder has nothing on screen any more: show the queue, or go idle.
    /// Запис більше нічого не показує: показуємо чергу або переходимо в очікування.
    private func rest(alert: String? = nil, notice: String? = nil) {
        if queued > 0 {
            phase = .processing
            if alert != nil { holdsAlert = true }
            if settings.showHUD { HUDController.shared.showProcessing() }
            return
        }
        let wasIdle = phase == .idle
        phase = .idle
        if let alert = alert ?? earlierAlert {
            holdsAlert = false
            HUDController.shared.finish(error: settings.showHUD ? alert : nil)
        } else if let notice, settings.showHUD {
            HUDController.shared.finish(notice: notice)
        } else if !wasIdle {
            HUDController.shared.hide()
        }
    }

    /// Ends one queued dictation. Its message and sound wait while the next recording is running:
    /// a chime would end up in that recording.
    /// Завершує одне диктування з черги. Його повідомлення й звук чекають, доки триває наступний
    /// запис: сигнал потрапив би в той запис.
    private func conclude(alert: String? = nil, notice: String? = nil, sound: SoundCue? = nil) {
        guard phase == .processing, queued <= 1 else {
            if alert != nil { holdsAlert = true }
            return
        }
        let alert = alert ?? earlierAlert
        holdsAlert = false
        phase = .idle
        if let alert {
            HUDController.shared.finish(error: settings.showHUD ? alert : nil)
        } else if let notice, settings.showHUD {
            HUDController.shared.finish(notice: notice)
        } else {
            HUDController.shared.hide()
        }
        if let sound, settings.playSounds { SoundService.shared.play(sound, style: settings.soundStyle) }
        scheduleIdleUnload()
        if resumesRecovery {
            resumesRecovery = false
            recoverPendingRecordings(after: .seconds(10), since: 86_400)
        }
    }

    private static func practiceFieldSelection() -> SelectionReader.Selection {
        guard let view = NSApp.keyWindow?.firstResponder as? NSTextView else { return .none }
        let range = view.selectedRange()
        guard range.length > 0 else { return .none }
        return .text((view.string as NSString).substring(with: range),
                     range: CFRange(location: range.location, length: range.length))
    }

    /// Sleep or quitting ends the recording but keeps it: it is transcribed after waking or on the
    /// next launch. / Сон або вихід завершує запис, але зберігає його: він розпізнається після
    /// пробудження чи наступного запуску.
    func interruptRecording() {
        if phase == .preparing { stopRequested = true }
        guard phase == .recording else { return }
        endStopping()
        backgroundAudio.end()
        if let result = try? capture.stop() {
            if result.rms < 0.0016, result.peak < 0.01 {
                AudioStore.delete(path: result.url.path)
            } else {
                store.insert(text: "", rawText: nil, engine: nil, language: nil, duration: result.duration, latency: 0,
                             appName: targetFocus?.application.localizedName, audioPath: result.url.path,
                             status: .unrecovered, cleanupEngine: nil,
                             error: String(localized: "Interrupted by sleep or quitting. Tacet will transcribe it by itself."))
                refreshHistory()
            }
        }
        rest()
    }

    // MARK: Processing

    private func process(clip: AudioClip,
                         existingEntryID: String?,
                         allowPaste: Bool,
                         allowClipboard: Bool,
                         autoRetry: Bool,
                         inBackground: Bool = false,
                         focus: SelectionReader.Focus? = nil,
                         selection: SelectionReader.Selection = .none) async {
        updateRestart.activeTranscriptions += 1
        defer { updateRestart.activeTranscriptions -= 1 }
        let started = Date()
        let appName = focus?.application.localizedName

        if let issue = settings.gatewayActivationIssue {
            recordFailure(PipelineFailure(attempts: [Attempt(engine: EngineID.hostedGateway, error: issue, latency: 0)]),
                          clip: clip, latency: 0, appName: appName, existingEntryID: existingEntryID,
                          autoRetry: false, inBackground: inBackground)
            return
        }

        let engineConfiguration = settings.engineConfiguration
        let expectedLanguage: String? = focus?.application.bundleIdentifier
            .flatMap { languageMemory.language(for: $0) }

        let pipelineSettings = PipelineSettings(
            languageOverride: settings.languageOverride,
            engineOrder: settings.activeEngineOrder,
            dualLanguageCheck: settings.dualLanguageCheck,
            cloudTimeout: settings.cloudTimeout,
            expectedLanguage: expectedLanguage,
            tinyASRLanguage: TinyASRRecognizer.selectedLanguage
        )

        let result = await pipeline.transcribe(clip, settings: pipelineSettings, engines: engineConfiguration)
        guard !Task.isCancelled else { return }
        var translated = false

        switch result {
        case .success(let output):
            var text = output.transcript.text
            let sourceLanguage = TextLanguage.source(in: text, reported: output.transcript.language)
            var cleanupEngine: String?
            var notes: [String] = []
            // On-device results skip every cloud text step and say why, once per switch.
            // Результат із пристрою оминає всі хмарні кроки з текстом і раз на перехід пояснює чому.
            let local = output.localFallback
            var notice = localNotice.pending(for: local).map { (text: $0, fallback: local) }

            if output.partial {
                let completed = output.totalParts - output.failedParts
                let note = String(localized: "Only \(completed) of \(output.totalParts) parts were transcribed. The partial text is in History.")
                await deliver(text: text, raw: text, transcript: output.transcript, clip: clip,
                              latency: Date().timeIntervalSince(started), appName: appName,
                              cleanupEngine: nil, existingEntryID: existingEntryID, allowPaste: false,
                              allowClipboard: false, inBackground: inBackground, focus: focus,
                              note: (notes + [note]).joined(separator: "; "), partial: true, notice: notice)
                return
            }

            let configuration = settings.cleanupConfiguration

            /// The selected text a plain dictation takes the place of. / Виділений текст, на місце якого стає диктування.
            var replacedText: String?
            if allowPaste, settings.selectionEditing {
                switch selection {
                case .text where local != nil:
                    notes.append(LocalFallback.editsNeedCloud)
                case .text(let selectedText, _) where SelectionEditLimits.isTooLong(selectedText):
                    // Refused here, before anything is sent. / Відмовляємо тут, до будь-якого надсилання.
                    notes.append(SelectionEditLimits.tooLongMessage)
                case .text(let selectedText, _):
                    do {
                        if settings.hostedGatewayEnabled,
                           let outcome = try await selectionEditor.edit(selection: selectedText,
                                                                instruction: text,
                                                                configuration: configuration) {
                            guard !Task.isCancelled else { return }
                            if outcome.isDictation {
                                // Not a command: the dictation itself takes the place of the selection.
                                // Не команда: саме диктування стає на місце виділеного.
                                replacedText = selectedText
                            } else {
                                await applySelectionEdit(outcome.text.isEmpty ? "" : TextJoin.keepingEdges(of: selectedText, in: outcome.text),
                                                     original: selectedText,
                                                     instruction: text,
                                                     selection: selection,
                                                     focus: focus,
                                                     transcript: output.transcript,
                                                     clip: clip,
                                                     latency: Date().timeIntervalSince(started),
                                                     appName: appName,
                                                     cleanupEngine: cleanupEngine,
                                                     note: notes.isEmpty ? nil : notes.joined(separator: "; "))
                                Onboarding.shared.delivered(.init(text: outcome.text, raw: selectedText,
                                                                  language: output.transcript.language, edited: true, pasted: true))
                                return
                            }
                        } else {
                            notes.append(String(localized: "Selection edit failed. The instruction is in History."))
                        }
                    } catch {
                        notes.append(error.localizedDescription)
                    }
                    guard !Task.isCancelled else { return }
                case .unreadable:
                    notes.append(String(localized: "Selection could not be read. Text saved in History."))
                case .none:
                    break
                }
            }

            let editingSelection = allowPaste && settings.selectionEditing && selection != .none && replacedText == nil
            if local == nil, !editingSelection, settings.isCleanupConfigured,
               text.split(whereSeparator: \.isWhitespace).count >= 3 {
                let cleaned = await cleanupPipeline.clean(text, sourceLanguage: sourceLanguage, configuration: configuration)
                guard !Task.isCancelled else { return }
                if cleaned.changed {
                    text = cleaned.text
                    cleanupEngine = cleaned.engine
                }
                if let issue = cleaned.issue {
                    NSLog("Tacet: correction incomplete: %@", issue)
                    let note = String(localized: "Correction is unavailable now. Some text was inserted as recognised.")
                    notes.append(note)
                    if notice == nil { notice = (note, nil) }
                }
            }

            // Translation runs after cleanup: the model gets clean text and the
            // transcript keeps its original wording in History.
            if local == nil, !editingSelection, settings.hostedGatewayEnabled, settings.outputLanguage != "auto" {
                if sourceLanguage != settings.outputLanguage {
                    let outcome = await translator.translate(text,
                                                              to: settings.outputLanguage,
                                                              configuration: configuration, sourceLanguage: sourceLanguage)
                    if outcome.translated {
                        text = outcome.text
                        translated = true
                    } else {
                        notes.append(String(localized: "Translation unavailable. The original dictation was inserted."))
                    }
                }
            }

            guard !Task.isCancelled else { return }

            if let replacedText {
                await applySelectionEdit(TextJoin.keepingEdges(of: replacedText, in: text),
                                         original: replacedText,
                                         instruction: output.transcript.text,
                                         selection: selection,
                                         focus: focus,
                                         transcript: output.transcript,
                                         clip: clip,
                                         latency: Date().timeIntervalSince(started),
                                         appName: appName,
                                         cleanupEngine: cleanupEngine,
                                         note: notes.isEmpty ? nil : notes.joined(separator: "; "))
                Onboarding.shared.delivered(.init(text: text, raw: output.transcript.text, language: output.transcript.language,
                                                  translated: translated, pasted: true))
                return
            }

            let selectionAllowsPaste = !settings.selectionEditing || selection == .none
            await deliver(text: text,
                          raw: output.transcript.text,
                          transcript: output.transcript,
                          clip: clip,
                          latency: Date().timeIntervalSince(started),
                          appName: appName,
                          cleanupEngine: cleanupEngine,
                          existingEntryID: existingEntryID,
                          allowPaste: allowPaste && selectionAllowsPaste,
                          allowClipboard: allowClipboard && selectionAllowsPaste,
                          inBackground: inBackground,
                          focus: focus,
                          note: notes.isEmpty ? nil : notes.joined(separator: "; "),
                          notice: notice,
                          translated: translated)

        case .failure(let failure):
            // A brushed key that recorded a breath: nothing to keep, nothing to warn about.
            // Зачеплена клавіша, що записала подих: нема чого зберігати й про що попереджати.
            if failure.heardNothing, clip.duration < Self.accidentalPress, existingEntryID == nil || inBackground {
                if let existingEntryID { _ = store.delete(id: existingEntryID) }
                AudioStore.delete(path: clip.url.path)
                refreshHistory()
                if !inBackground {
                    status(String(localized: "No speech detected"))
                    conclude()
                }
                return
            }
            recordFailure(failure,
                          clip: clip,
                          latency: Date().timeIntervalSince(started),
                          appName: appName,
                          existingEntryID: existingEntryID,
                          autoRetry: autoRetry,
                          inBackground: inBackground)
        }
    }

    /// Replaces the selection with the result of the spoken instruction. An
    /// empty result removes the selection.
    private func applySelectionEdit(_ replacement: String,
                                    original: String,
                                    instruction: String,
                                    selection: SelectionReader.Selection,
                                    focus: SelectionReader.Focus?,
                                    transcript: Transcript,
                                    clip: AudioClip,
                                    latency: TimeInterval,
                                    appName: String?,
                                    cleanupEngine: String?,
                                    note: String?) async {
        var pasted = false
        var copied = false
        // Saying «replaced» when nothing changed hides a command that was not carried out.
        // «Замінено», коли нічого не змінилося, приховує невиконану команду.
        let unchanged = !Onboarding.shared.isPracticing && TextJoin.same(replacement, original)
        let unchangedMessage = String(localized: "The command changed nothing in the selected text.")
        if unchanged {
            // Nothing to put in place. / Нема чого замінювати.
        } else if Onboarding.shared.isPracticing {
            Onboarding.shared.put(replacement, replacingAll: true)
            pasted = true
        } else if settings.pasteAutomatically {
            if let focus, await SelectionReader.read(in: focus) == selection, focus.isCurrent {
                if replacement.isEmpty {
                    pasted = TextInserter.sendKey(0x33, to: focus.application)
                } else {
                    pasted = await TextInserter.paste(replacement, in: focus)
                }
            }
        } else if !replacement.isEmpty {
            copied = TextInserter.copy(replacement)
        }

        let finalNote = pasted || copied ? note : [
            note,
            unchanged ? unchangedMessage : String(localized: "Selection left unchanged. Result kept in History.")
        ].compactMap { $0 }.joined(separator: "; ")
        let displayed = replacement.isEmpty && pasted ? "(selection removed)" : replacement
        let entry = store.insert(text: displayed,
                                 rawText: instruction,
                                 engine: transcript.engine,
                                 language: transcript.language,
                                 duration: clip.duration,
                                 latency: latency,
                                 appName: appName,
                                 audioPath: clip.url.path,
                                 status: .ok,
                                 cleanupEngine: cleanupEngine,
                                 error: finalNote,
                                 original: unchanged ? nil : original)

        let message: String
        if unchanged {
            message = unchangedMessage
        } else if pasted {
            store.markInserted(id: entry.id)
            message = replacement.isEmpty ? String(localized: "Selection removed") : String(localized: "Selection replaced")
        } else if copied {
            message = String(localized: "Copied, selection untouched")
        } else {
            message = String(localized: "Selection left unchanged. Result kept in History.")
        }
        status(message)
        lastFailure = nil
        refreshHistory()
        if unchanged { conclude(notice: message, sound: .error) }
        else { conclude(alert: pasted || copied ? nil : message, sound: pasted || copied ? .success : .error) }
    }

    private func deliver(text: String,
                         raw: String,
                         transcript: Transcript,
                         clip: AudioClip,
                         latency: TimeInterval,
                         appName: String?,
                         cleanupEngine: String?,
                         existingEntryID: String?,
                         allowPaste: Bool,
                         allowClipboard: Bool,
                         inBackground: Bool,
                         focus: SelectionReader.Focus?,
                         note: String?,
                         partial: Bool = false,
                         notice: (text: String, fallback: LocalFallback?)? = nil,
                         translated: Bool = false) async {
        // A background attempt must not revive a deleted history entry.
        // Фоновий повтор не має відновлювати видалений запис історії.
        if let existingEntryID, store.entry(id: existingEntryID) == nil {
            if !inBackground { conclude() }
            return
        }

        var pasted = false
        var copied = false
        var deliveryNote = note
        if allowClipboard, !allowPaste || !settings.pasteAutomatically {
            copied = TextInserter.copy(text)
        } else if allowPaste, Onboarding.shared.isPracticing {
            Onboarding.shared.put(text, replacingAll: false)
            pasted = true
        } else if allowPaste, let focus, focus.application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  focus.isCurrent, TextInserter.isAccessibilityTrusted() {
            if !settings.selectionEditing || !SelectionReader.hasNewSelection(in: focus) {
                let sides = SelectionReader.neighbours(in: focus)
                pasted = await TextInserter.paste(TextJoin.joined(text, before: sides?.before, after: sides?.after,
                                                                  language: translated ? settings.outputLanguage : transcript.language), in: focus)
            }
        }

        if allowPaste, settings.pasteAutomatically, !pasted {
            deliveryNote = [
                note,
                pasteHotkeyAvailable
                    ? String(localized: "The text field changed. Click where the text goes and press \(Self.pasteShortcut).")
                    : String(localized: "Could not insert safely. Text saved in History.")
            ].compactMap { $0 }.joined(separator: "; ")
        }

        if let bundleID = focus?.application.bundleIdentifier, let language = transcript.language {
            languageMemory.remember(language, for: bundleID)
        }

        let entryID: String
        if let existingEntryID {
            entryID = existingEntryID
            store.setDuration(id: existingEntryID, duration: clip.duration)
            store.update(id: existingEntryID,
                         text: text,
                         rawText: raw,
                         engine: transcript.engine,
                         language: transcript.language,
                         latency: latency,
                         status: .ok,
                         cleanupEngine: cleanupEngine,
                         error: deliveryNote)
        } else {
            let entry = store.insert(text: text,
                                     rawText: raw,
                                     engine: transcript.engine,
                                     language: transcript.language,
                                     duration: clip.duration,
                                     latency: latency,
                                     appName: appName,
                                     audioPath: clip.url.path,
                                     status: .ok,
                                     cleanupEngine: cleanupEngine,
                                     error: deliveryNote)
            entryID = entry.id
        }

        if pasted { store.markInserted(id: entryID) }
        refreshHistory()
        guard !inBackground else {
            if phase == .idle { scheduleIdleUnload() }
            return
        }

        let message: String
        if pasted {
            message = String(localized: "Inserted")
        } else if copied {
            message = String(localized: "Copied to clipboard, press ⌘V")
        } else if let deliveryNote {
            message = deliveryNote
        } else {
            message = String(localized: "Recovered — open History to copy")
        }
        let failedToDeliver = partial || (!pasted && !copied && (allowPaste || focus != nil))
        lastFailure = nil
        if let notice, !failedToDeliver {
            // The text arrived; say which mode produced it. The notice counts as shown only here,
            // so a failed or background delivery leaves it for the next dictation.
            // Текст доставлено; кажемо, який режим його дав. Повідомлення вважається показаним
            // лише тут, тож невдала чи фонова доставка лишає його наступному диктуванню.
            status(notice.text)
            if phase == .processing, queued <= 1 { localNotice.shown(notice.fallback) }
            conclude(notice: notice.text, sound: .success)
        } else {
            status(message)
            conclude(alert: failedToDeliver ? message : nil, sound: failedToDeliver ? .error : .success)
        }
        Onboarding.shared.delivered(.init(text: text, raw: raw, language: transcript.language,
                                          translated: translated, pasted: pasted))
    }

    private func recordFailure(_ failure: PipelineFailure,
                               clip: AudioClip,
                               latency: TimeInterval,
                               appName: String?,
                               existingEntryID: String?,
                               autoRetry: Bool,
                               inBackground: Bool) {
        let message = failure.localizedDescription
        var failedID: String?

        if let existingEntryID {
            // Do not resurrect an entry the user deleted mid-retry.
            if store.entry(id: existingEntryID) != nil {
                store.update(id: existingEntryID,
                             text: "",
                             rawText: nil,
                             engine: nil,
                             language: nil,
                             latency: latency,
                             status: .unrecovered,
                             cleanupEngine: nil,
                             error: message)
                failedID = existingEntryID
            }
        } else {
            let entry = store.insert(text: "",
                                     rawText: nil,
                                     engine: nil,
                                     language: nil,
                                     duration: clip.duration,
                                     latency: latency,
                                     appName: appName,
                                     audioPath: clip.url.path,
                                     status: .unrecovered,
                                     cleanupEngine: nil,
                                     error: message)
            failedID = entry.id
        }

        refreshHistory()
        guard !inBackground else {
            if phase == .idle { scheduleIdleUnload() }
            return
        }

        lastFailure = message
        status(String(localized: "Failed: \(message)"))
        let alert: String
        let tinyLanguage = TinyASRRecognizer.language(override: settings.languageOverride,
                                                       selected: TinyASRRecognizer.selectedLanguage)
        if let reason = failure.attempts.cloudFailure,
           let tinyLanguage, !TinyASRRecognizer.shared.isConfigured(for: tinyLanguage),
           !ParakeetRecognizer.shared.isConfigured(for: settings.languageOverride) {
            alert = reason.downloadHint
        } else if let reason = failure.attempts.cloudFailure,
                  TinyASRRecognizer.selectedLanguage == nil,
                  !ParakeetRecognizer.shared.isConfigured(for: settings.languageOverride),
                  settings.languageOverride.map(ParakeetRecognizer.supports) != false {
            alert = (reason == .quota ? SoloDownload.shared.startAfterLimit() : nil) ?? reason.downloadHint
        } else if failure.heardNothing {
            alert = String(localized: "No speech detected")
        } else if failure.audioQuotaExhausted {
            alert = String(localized: "Dictation limit reached. See Plan and usage.")
        } else {
            alert = String(localized: "Not transcribed, recording kept")
        }
        conclude(alert: alert, sound: .error)
        if autoRetry, !failure.audioQuotaExhausted, !failure.heardNothing, let failedID {
            scheduleRetry(entryID: failedID, clip: clip)
        }
    }

    /// One quiet retry a few seconds later. A flapping network is far more
    /// common than a real outage, and losing the thought is worse than one
    /// extra request.
    private func scheduleRetry(entryID: String, clip: AudioClip) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self else { return }
            defer { if !Task.isCancelled { self.retryTask = nil } }
            guard self.phase == .idle, !self.updateRestart.isRestarting else { return }
            await self.process(clip: clip,
                               existingEntryID: entryID,
                               allowPaste: false,
                               allowClipboard: false,
                               autoRetry: false,
                               inBackground: true)
            if self.store.entry(id: entryID)?.status == .ok { self.announceRecovery() }
        }
    }

    // MARK: History actions

    static let pasteShortcut = "⌃⌥⌘V"

    func pasteLast() {
        guard phase == .idle, !pastingLast, !updateRestart.isRestarting else { return }
        guard let last = store.last() else {
            tell(String(localized: "No dictation to paste yet"))
            return
        }
        guard TextInserter.isAccessibilityTrusted() else {
            tell(String(localized: "Enable Accessibility in Settings to paste the last dictation"))
            return
        }
        guard let focus = SelectionReader.Focus(),
              focus.application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              focus.element != nil else {
            tell(String(localized: "Focus a text field to paste the last dictation"))
            return
        }
        pastingLast = true
        Task {
            defer { pastingLast = false }
            if !(await TextInserter.paste(last.text, in: focus)) {
                tell(String(localized: "Could not paste the last dictation"))
            }
        }
    }

    static let fixShortcut = "⌃⌥⌘F"

    /// Corrects the selection, or the whole field when nothing is selected, with no speaking.
    /// Виправляє виділене, а без виділення — весь текст поля, нічого не диктуючи.
    func fixText() {
        guard phase == .idle, !isStarting, !pastingLast, !updateRestart.isRestarting else { return }
        guard settings.hostedGatewayEnabled else {
            tell(LocalFallback.editsNeedCloud)
            return
        }
        guard TextInserter.isAccessibilityTrusted() else {
            tell(String(localized: "Enable Accessibility in Settings to fix text"))
            return
        }
        guard let focus = SelectionReader.Focus(),
              focus.application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            tell(Self.nothingToFix)
            return
        }
        phase = .processing
        status(String(localized: "Fixing the text…"))
        if settings.showHUD { HUDController.shared.showProcessing(title: String(localized: "Fixing the text…")) }
        enqueue { [self] in
            updateRestart.activeTranscriptions += 1
            defer { updateRestart.activeTranscriptions -= 1 }
            await fix(in: focus)
        }
    }

    private static var nothingToFix: String {
        String(localized: "Click in a text field or select text, then press \(fixShortcut).")
    }

    private func fix(in focus: SelectionReader.Focus) async {
        let started = Date()
        let caret = SelectionReader.caret(in: focus)
        var selection = await SelectionReader.read(in: focus)
        var whole = false
        if selection == .none, let all = await SelectionReader.selectAll(in: focus) {
            selection = all
            whole = true
        }
        /// Ends without touching the text. / Завершує, не чіпаючи тексту.
        func stop(alert: String? = nil, notice: String? = nil) async {
            if whole { await SelectionReader.restore(caret, from: selection, in: focus) }
            if let message = alert ?? notice { status(message) }
            conclude(alert: alert, notice: notice, sound: alert == nil ? .success : .error)
        }
        guard case .text(let original, _) = selection, original.contains(where: { $0.isLetter }) else {
            await stop(alert: Self.nothingToFix)
            return
        }
        guard !TextFix.hasAttachments(original) else {
            await stop(alert: String(localized: "There are pictures or files in the text. Select only the words."))
            return
        }
        guard !SelectionEditLimits.isTooLong(original) else {
            await stop(alert: SelectionEditLimits.tooLongMessage)
            return
        }
        let answer: String
        do {
            if paidUntil < Date() {
                guard TextFix.isIncluded(in: try await AccountPlansClient.request().plan) else {
                    await stop(alert: String(localized: "Fixing a whole text is part of paid plans: Connection → Plan and usage."))
                    return
                }
                paidUntil = Date().addingTimeInterval(600)
            }
            guard let outcome = try await selectionEditor.edit(selection: original, instruction: TextFix.instruction,
                                                               configuration: settings.cleanupConfiguration),
                  !outcome.isDictation, !outcome.text.isEmpty, TextFix.isPlausible(outcome.text, for: original) else {
                await stop(alert: String(localized: "Could not fix the text. Try again."))
                return
            }
            answer = TextJoin.keepingEdges(of: original, in: outcome.text)
        } catch {
            await stop(alert: error.localizedDescription)
            return
        }
        guard !TextJoin.same(answer, original) else {
            await stop(notice: String(localized: "No mistakes found in the text."))
            return
        }
        // The text may have changed while the answer was on its way. / Поки йшла відповідь, текст міг змінитися.
        var pasted = false
        if await SelectionReader.read(in: focus) == selection, focus.isCurrent {
            pasted = await TextInserter.paste(answer, in: focus)
        }
        let failure = String(localized: "The text could not be replaced. The result is in History.")
        let entry = store.insert(text: answer, rawText: nil, engine: nil, language: nil, duration: 0,
                                 latency: Date().timeIntervalSince(started), appName: focus.application.localizedName,
                                 audioPath: nil, status: .ok, cleanupEngine: settings.cleanupConfiguration.provider,
                                 error: pasted ? nil : failure, original: original)
        if pasted { store.markInserted(id: entry.id) }
        refreshHistory()
        if pasted {
            status(String(localized: "Text fixed"))
            conclude(sound: .success)
        } else {
            status(failure)
            conclude(alert: failure, sound: .error)
        }
    }

    func copyOriginal(_ entry: HistoryEntry) {
        guard let original = entry.original else { return }
        TextInserter.copy(original)
        status(String(localized: "Copied"))
    }

    private func tell(_ text: String) {
        status(text)
        if settings.showHUD, phase == .idle { HUDController.shared.finish(error: text) }
    }

    func copyLast() {
        guard let last = store.last(), !last.text.isEmpty else {
            status(String(localized: "Nothing to copy yet"))
            return
        }
        TextInserter.copy(last.text)
        status(String(localized: "Last dictation copied"))
    }

    func copy(_ entry: HistoryEntry) {
        guard !entry.text.isEmpty else { return }
        TextInserter.copy(entry.text)
        status(String(localized: "Copied"))
    }

    func retry(_ entry: HistoryEntry) {
        guard let url = entry.audioURL, FileManager.default.fileExists(atPath: url.path) else {
            status(String(localized: "The recording is gone"))
            return
        }
        guard phase == .idle, !isStarting, !updateRestart.isRestarting else { return }

        phase = .processing
        status(String(localized: "Retrying…"))
        if settings.showHUD { HUDController.shared.showProcessing() }

        enqueue { [self] in
            do {
                let clip = try await Task.detached(priority: .userInitiated) { try AudioClip.load(url: url) }.value
                await process(clip: clip,
                              existingEntryID: entry.id,
                              allowPaste: false,
                              allowClipboard: true,
                              autoRetry: false)
            } catch {
                store.update(id: entry.id,
                             text: entry.text,
                             rawText: entry.rawText,
                             engine: entry.engine,
                             language: entry.language,
                             latency: entry.latency,
                             status: entry.status,
                             cleanupEngine: entry.cleanupEngine,
                             error: error.localizedDescription)
                refreshHistory()
                lastFailure = error.localizedDescription
                status(error.localizedDescription)
                conclude(alert: error.localizedDescription)
            }
        }
    }

    func delete(_ entry: HistoryEntry) {
        if let path = store.delete(id: entry.id) {
            AudioStore.delete(path: path)
        }
        refreshHistory()
    }

    func deleteAll() {
        guard phase == .idle else { return }
        recoveryTask?.cancel()
        retryTask?.cancel()
        store.deleteAll()
        AudioStore.deleteAll()
        refreshHistory()
    }

    func refreshHistory() {
        store.entriesAsync(limit: 500) { [weak self] entries in
            self?.history = entries
        }
        Task { [weak self, store] in
            let pending = await Task.detached { store.unrecovered().filter { $0.audioPath?.isEmpty == false }.count }.value
            self?.pendingCount = pending
        }
    }

    func purgeAudio() {
        let days = settings.keepAudioDays
        Task.detached(priority: .utility) {
            AudioStore.purge(olderThanDays: days, keeping: AudioStore.unrecoveredPaths())
        }
    }

    // MARK: Helpers

    func reserveUpdateRestart() -> Bool {
        updateRestart.reserve(isIdle: phase == .idle && queued == 0 && !isStarting && !pastingLast)
    }

    func releaseUpdateRestart() {
        updateRestart.release()
    }

    private func status(_ text: String) {
        statusNote = text
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                if self.phase == .idle, self.lastFailure == nil { self.statusNote = String(localized: "Ready") }
            }
        }
    }

    private func handleUnmutedMicrophone() {
        lastFailure = nil
        status(String(localized: "The microphone was muted in macOS — Tacet turned it on. Dictate again."))
        rest(alert: String(localized: "Microphone turned on — dictate again"))
        if settings.playSounds { SoundService.shared.play(.error, style: settings.soundStyle) }
    }

    /// The microphone is silent at the system level: say so and open the pane
    /// that fixes it, instead of reporting "no speech".
    private func handleBlockedMicrophone() {
        lastFailure = String(localized: "Microphone blocked")
        status(String(localized: "Microphone is blocked — allow Tacet in System Settings"))
        rest(alert: String(localized: "Microphone blocked"))
        if settings.playSounds { SoundService.shared.play(.error, style: settings.soundStyle) }
        guard !didOpenMicrophoneSettings else { return }
        didOpenMicrophoneSettings = true
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    private func ensureMicrophone() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }

    var menuBarMark: MenuBarMark {
        switch phase {
        case .preparing: return .preparing
        case .recording: return .recording
        case .processing: return .processing
        case .idle: return lastFailure == nil ? .ready : .attention
        }
    }

    /// Recordings whose text never arrived, still on disk.
    @Published private(set) var pendingCount = 0

    /// A lone modifier, optionally a specific side of it.
    private var isModifierOnlyHotkey: Bool {
        guard HotkeyFormat.singleModifier(settings.hotkeyModifiers) != nil else { return false }
        return settings.hotkeyKeyCode == 0 || HotkeyFormat.isModifierKeyCode(settings.hotkeyKeyCode)
    }

    /// Shown in the menu so the hotkey is discoverable without opening Settings.
    var hotkeyHint: String {
        if hotkeyNeedsAccessibility {
            return String(localized: "Allow Accessibility for Tacet: the hotkey needs it")
        }
        guard !activeHotkey.isEmpty else {
            return String(localized: "No free hotkey — open Settings and record another")
        }
        return settings.hotkeyMode == "hold"
            ? String(localized: "Hold \(activeHotkey) to dictate")
            : String(localized: "Press \(activeHotkey) to start and stop")
    }
}
