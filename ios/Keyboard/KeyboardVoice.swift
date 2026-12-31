import UIKit

/// Dictation recorded and sent by the keyboard itself, with no trip to the app. Apple does not promise
/// keyboards a microphone, so every caller must be ready for `.unavailable` and use the app instead.
/// Диктування, яке клавіатура записує й надсилає сама, без переходу в застосунок. Apple не обіцяє
/// клавіатурам мікрофон, тож кожен виклик має бути готовий до `.unavailable` і скористатися застосунком.
@MainActor
final class KeyboardVoice {
    enum Event {
        case recording, processing
        case finished(String, warning: String?)
        /// The words were a command about the text of the field. / Слова були командою щодо тексту поля.
        case command(String)
        case failed(String)
        /// The microphone did not start here. / Мікрофон тут не запустився.
        case unavailable
    }

    struct Job {
        let layout: KeyboardLayout
        let selection: String?
        let grant: DictationBridge.VoiceGrant
        /// The field it was started in: an unsent recording never goes into another one.
        /// Поле, у якому почато диктування: ненадісланий запис ніколи не потрапляє в інше.
        let document: UUID?
        /// The field has text and nothing is selected, so the words may be a command about it.
        /// У полі є текст і нічого не виділено, тож слова можуть бути командою щодо нього.
        var mayCommand = false
    }

    static let longest: TimeInterval = 15 * 60
    static let startTimeout: Duration = .seconds(7)

    var onEvent: ((Event) -> Void)?
    private var capture: WebAudioCapture?
    private var job: Job?
    private var recording: KeyboardRecording?
    /// Parts already being recognised while the rest is spoken. / Частини, які вже розпізнаються.
    private var early: [URL: Task<Transcript, Error>] = [:]
    private var started = false
    private var startLimit: Task<Void, Never>?
    private var processing: Task<Void, Never>?
    /// Raised when the keyboard stops waiting: the work goes on, and its text only goes to the saved ones.
    /// Збільшується, коли клавіатура перестає чекати: робота триває, а її текст потрапляє лише до збережених.
    private var generation = 0
    /// Shared: a new keyboard in this process must not pick up a recording that is still in work.
    /// Спільна: нова клавіатура в цьому процесі не має підхопити запис, який ще в роботі.
    private static var active: Set<UUID> = []
    /// A recording whose request failed; the next tap in the same field sends it again.
    /// Запис, запит якого не вдався; наступний дотик у тому самому полі надсилає його ще раз.
    private var unsent: (recording: KeyboardRecording, job: Job, until: Date)?
    private static var recoverAfter = Date.distantPast

    func begin(_ job: Job, in view: UIView) {
        cancel()
        self.job = job
        started = false
        if let unsent, unsent.until > Date(), unsent.job.selection == job.selection,
           unsent.job.document == job.document {
            self.unsent = nil
            recording = unsent.recording
            finish()
            return
        }
        let recording = KeyboardRecording(layout: job.layout)
        self.recording = recording
        Self.active.insert(recording.id)
        let capture = WebAudioCapture()
        self.capture = capture
        capture.onReady = { [weak capture] in capture?.start() }
        capture.onStarted = { [weak self] in
            guard let self, self.capture != nil else { return }
            started = true
            startLimit?.cancel()
            onEvent?(.recording)
        }
        capture.onAudio = { [weak self] data, level in
            guard let self, let recording = self.recording else { return }
            if let part = recording.append(data, loudness: level) {
                early[part] = Task { try await Self.transcribe(part, job: job) }
            }
            if recording.seconds >= Self.longest { finish() }
        }
        capture.onEnded = { [weak self] _ in
            guard let self, self.capture != nil else { return }
            // An interruption (a call, another recorder) ends the dictation with what was said so far.
            // Переривання (дзвінок, інший запис) завершує диктування тим, що вже сказано.
            if started { finish() } else { giveUp() }
        }
        capture.attach(to: view)
        startLimit = Task { [weak self] in
            do { try await Task.sleep(for: Self.startTimeout) } catch { return }
            guard let self, !started, self.capture != nil else { return }
            giveUp()
        }
    }

    /// Stops recording and turns it into text. / Зупиняє запис і перетворює його на текст.
    func finish() {
        guard let job, let recording, processing == nil else { return }
        stopCapture()
        self.recording = nil
        recording.close()
        guard !recording.parts.isEmpty else {
            onEvent?(.failed(String(localized: "No speech was recorded. Try a longer phrase.")))
            return
        }
        onEvent?(.processing)
        let turn = generation
        let early = early
        self.early = [:]
        processing = Task { [weak self] in
            let release = Self.stayAwake()
            defer { release() }
            let result: Result<(text: String, warning: String?, command: Bool), Error>
            do { result = .success(try await Self.text(for: recording, job: job, early: early)) } catch { result = .failure(error) }
            var failure: Error?
            switch result {
            case .success(let done):
                // The recording goes only after its text is stored. / Запис зникає лише після збереження тексту.
                if (try? DictationBridge.addDictation(done.text)) != nil { recording.delete() }
            case .failure(let error):
                failure = error
                if Plausibility.isNoSpeech(error) || job.selection != nil && !Self.isTemporary(error) { recording.delete() }
            }
            guard let self else { return }
            Self.active.remove(recording.id)
            guard turn == generation else { return }
            processing = nil
            guard let failure else {
                if case .success(let done) = result {
                    onEvent?(done.command ? .command(done.text) : .finished(done.text, warning: done.warning))
                }
                return
            }
            if case RecognitionError.http(let status, _) = failure, status == 401 {
                DictationBridge.clearVoiceGrant(token: job.grant.token)
                onEvent?(.failed(String(localized: "Open Tacet and sign in to dictate.")))
            } else if Self.isTemporary(failure) {
                unsent = (recording, job, Date().addingTimeInterval(120))
                Self.active.insert(recording.id)
                onEvent?(.failed(String(localized: "Could not reach Tacet. Tap the microphone to send the recording again.")))
            } else {
                onEvent?(.failed(failure.localizedDescription))
            }
        }
    }

    /// Turns recordings an earlier keyboard left behind into saved texts.
    /// Перетворює записи, що лишилися від попередньої клавіатури, на збережені тексти.
    func recover(_ grant: DictationBridge.VoiceGrant) {
        guard Self.recoverAfter < Date() else { return }
        let left = KeyboardRecording.leftovers(except: Self.active)
        guard !left.isEmpty else { return }
        Self.recoverAfter = Date().addingTimeInterval(300)
        for recording in left { Self.active.insert(recording.id) }
        Task { [weak self] in
            for recording in left {
                do {
                    let done = try await Self.text(for: recording, job: .init(layout: recording.layout, selection: nil, grant: grant, document: nil), early: [:])
                    try DictationBridge.addDictation(done.text)
                    recording.delete()
                } catch where Plausibility.isNoSpeech(error) {
                    recording.delete()
                } catch {
                    // A recording the service keeps refusing is not sent on every opening for a week.
                    // Запис, який сервіс раз у раз відхиляє, не надсилаємо щоразу протягом тижня.
                    if !Self.isTemporary(error) { recording.noteRefusal() }
                }
                Self.active.remove(recording.id)
            }
        }
    }

    /// Paid plans only; the answer is remembered for ten minutes. / Лише платні тарифи; пам'ятаємо десять хвилин.
    private static var paidUntil = Date.distantPast

    /// The new text for a command about everything in the field, or a fix of it; nil: nothing to change.
    /// Новий текст за командою щодо всього поля або його виправлення; nil — змінювати нічого.
    func rewrite(_ text: String, command: String?, layout: KeyboardLayout) async throws -> String? {
        if command == nil, Self.paidUntil < Date() {
            guard WholeTextFix.isIncluded(in: try await AccountPlansClient.request().plan) else {
                throw RecognitionError.failed(String(localized: "Fixing a whole text is part of paid plans. Open Tacet to choose a plan."))
            }
            Self.paidUntil = Date().addingTimeInterval(600)
        }
        let edited = try await SelectionEditor(session: SharedSession.cloud)
            .edit(selection: text, instruction: command ?? WholeTextFix.instruction(for: layout), configuration: Self.textConfiguration)
        guard let edited, !edited.isDictation, edited.text != text.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return KeyboardSelection.keepingEdges(of: text, in: edited.text)
    }

    /// Corrects a whole text for the wand; needs no microphone and no app.
    /// Виправляє цілий текст для палички; не потребує ні мікрофона, ні застосунку.
    func fix(_ text: String, layout: KeyboardLayout, grant: DictationBridge.VoiceGrant) {
        cancel()
        let turn = generation
        processing = Task { [weak self] in
            do {
                if Self.paidUntil < Date() {
                    guard WholeTextFix.isIncluded(in: try await AccountPlansClient.request().plan) else {
                        throw RecognitionError.failed(String(localized: "Fixing a whole text is part of paid plans. Open Tacet to choose a plan."))
                    }
                    Self.paidUntil = Date().addingTimeInterval(600)
                }
                let edited = try await SelectionEditor(session: SharedSession.cloud)
                    .edit(selection: text, instruction: WholeTextFix.instruction(for: layout), configuration: Self.textConfiguration)
                guard let self, turn == generation else { return }
                processing = nil
                if edited?.isDictation == true { throw RecognitionError.failed(String(localized: "No mistakes found in the text.")) }
                guard let edited, edited.text != text.trimmingCharacters(in: .whitespacesAndNewlines) else {
                    onEvent?(.failed(String(localized: "No mistakes found in the text.")))
                    return
                }
                try? DictationBridge.addDictation(edited.text)
                onEvent?(.finished(edited.text, warning: nil))
            } catch {
                guard let self, turn == generation else { return }
                processing = nil
                if case RecognitionError.http(let status, _) = error, status == 401 {
                    DictationBridge.clearVoiceGrant(token: grant.token)
                    onEvent?(.failed(String(localized: "Open Tacet and sign in to dictate.")))
                } else {
                    onEvent?(.failed(error.localizedDescription))
                }
            }
        }
    }

    private nonisolated static var textConfiguration: CleanupConfiguration {
        CleanupConfiguration(provider: EngineID.hostedGateway, baseURL: "",
                             model: ProviderCatalog.defaultChatModel(for: EngineID.hostedGateway),
                             timeout: ProviderCatalog.gatewayRequestTimeout)
    }

    /// The keyboard no longer waits. What was said is still turned into text and saved; a voice command for a
    /// selection means nothing without it and is dropped.
    /// Клавіатура більше не чекає. Сказане все одно стане збереженим текстом; голосова команда для виділення
    /// без нього нічого не означає, тож відкидається.
    func cancel() {
        if started, processing == nil, let recording, let job {
            if job.selection == nil, recording.seconds >= 1 {
                generation += 1
                finish()
            } else {
                stopCapture()
                recording.close()
                recording.delete()
                Self.active.remove(recording.id)
            }
        }
        stopCapture()
        generation += 1
        processing = nil
        early.values.forEach { $0.cancel() }
        early = [:]
        recording = nil
        started = false
        job = nil
    }

    /// Leaves the field: an unsent recording stays on disk and is recognised later.
    /// Поле покинуто: ненадісланий запис лишається на диску й розпізнається пізніше.
    func discardUnsent() {
        if let unsent { Self.active.remove(unsent.recording.id) }
        unsent = nil
        Self.recoverAfter = .distantPast
    }

    /// Asks iOS for time to finish after the keyboard has gone. / Просить в iOS час завершити після зникнення.
    private nonisolated static func stayAwake() -> @Sendable () -> Void {
        let done = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Finish the dictation") { expired in
            if expired { done.signal() } else { done.wait() }
        }
        return { done.signal() }
    }

    private func giveUp() {
        stopCapture()
        recording?.delete()
        recording = nil
        job = nil
        onEvent?(.unavailable)
    }

    private func stopCapture() {
        startLimit?.cancel()
        startLimit = nil
        let capture = capture
        self.capture = nil
        capture?.tearDown()
    }

    nonisolated static func isTemporary(_ error: Error) -> Bool {
        if error is URLError { return true }
        if case RecognitionError.http(let status, _) = error { return status >= 500 }
        return false
    }

    /// 16-bit mono PCM with a WAV header.
    nonisolated static func wav(_ pcm: Data) -> Data {
        var data = Data()
        func put(_ text: String) { data.append(contentsOf: text.utf8) }
        func put32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        put("RIFF"); put32(36 + pcm.count); put("WAVEfmt "); put32(16); put16(1); put16(1)
        put32(Int(WebAudioCapture.sampleRate)); put32(KeyboardRecording.bytesPerSecond); put16(2); put16(16)
        put("data"); put32(pcm.count)
        data.append(pcm)
        return data
    }

    private nonisolated static func transcribe(_ url: URL, job: Job) async throws -> Transcript {
        guard let spec = ProviderCatalog.spec(EngineID.hostedGateway), let endpoint = spec.endpoint("audio/transcriptions") else {
            throw RecognitionError.notConfigured("Tacet")
        }
        let engine = CloudRecognizer(configuration: .init(
            id: spec.id, displayName: spec.name, baseURL: endpoint, model: ProviderCatalog.defaultASRModel(for: spec.id),
            spec: spec, timeout: ProviderCatalog.gatewayRequestTimeout))
        // With translation on or a voice command for a selection, the spoken language is unknown.
        // Коли ввімкнено переклад або це голосова команда для виділення, мова мовлення невідома.
        let language = job.grant.translatesToLayout || job.selection != nil ? nil : LanguagePolicy.normalize(job.layout.speechLocale)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let clip = AudioClip(url: url, duration: Double(max(0, size - 44)) / Double(Int(WebAudioCapture.sampleRate) * 2), samples: [])
        do { return try await engine.transcribe(clip, language: language) } catch where isTemporary(error) {
            try await Task.sleep(for: .seconds(1))
            return try await engine.transcribe(clip, language: language)
        }
    }

    private nonisolated static func text(for recording: KeyboardRecording, job: Job,
                                         early: [URL: Task<Transcript, Error>]) async throws -> (text: String, warning: String?, command: Bool) {
        var heard: [Transcript] = []
        for part in await recording.parts {
            do {
                if let ready = early[part], let value = try? await ready.value { heard.append(value) }
                else { heard.append(try await transcribe(part, job: job)) }
            } catch where Plausibility.isNoSpeech(error) { continue }
        }
        let words = heard.map(\.text).joined(separator: job.layout.usesPinyin ? "" : " ")
        guard let first = heard.first, words.contains(where: { $0.isLetter || $0.isNumber }) else { throw RecognitionError.noSpeech }
        let transcript = (text: words, language: first.language)
        let target = job.grant.translatesToLayout ? job.layout.rawValue : nil
        try Task.checkCancellation()
        let configuration = textConfiguration
        if let selection = job.selection {
            let edited = try await SelectionEditor(session: SharedSession.cloud)
                .edit(selection: selection, instruction: transcript.text, configuration: configuration)
            guard let edited, edited.isDictation || edited.text != selection.trimmingCharacters(in: .whitespacesAndNewlines) else {
                throw RecognitionError.failed(String(localized: "The voice command could not be applied. The selected text was kept."))
            }
            // Not a command: the dictation itself, corrected below, takes the place of the selection.
            // Не команда: на місце виділеного стає саме диктування, виправлене нижче.
            if !edited.isDictation { return (edited.text, nil, false) }
        }
        if job.mayCommand, job.selection == nil, FieldCommand.isCandidate(words) {
            // Both at once, so ordinary dictation does not wait longer. / Обидва разом, щоб диктування не чекало довше.
            async let command = FieldCommand.isCommand(words, configuration: configuration)
            async let typed = typedText(transcript.text, reported: transcript.language, target: target, configuration: configuration)
            if await command { return (words, nil, true) }
            let done = await typed
            return (done.text, done.warning, false)
        }
        let done = await typedText(transcript.text, reported: transcript.language, target: target, configuration: configuration)
        return (done.text, done.warning, false)
    }

    /// Dictation made ready to type: translated to the keyboard's language or cleaned.
    /// Диктування, готове до вставки: перекладене мовою клавіатури або очищене.
    private nonisolated static func typedText(_ words: String, reported: String?, target: String?,
                                              configuration: CleanupConfiguration) async -> (text: String, warning: String?) {
        let transcript = (text: words, language: reported)
        let source = TextLanguage.source(in: transcript.text, reported: transcript.language)
        if let target, source != target {
            let translated = await Translator(session: SharedSession.cloud).translate(
                transcript.text, to: target, configuration: configuration, sourceLanguage: source, correctRecognition: true)
            return (translated.text, translated.translated ? nil
                : String(localized: "Translation unavailable. The original dictation was inserted."))
        }
        let cleaned = await CleanupPipeline(session: SharedSession.cloud).clean(
            transcript.text, sourceLanguage: source, configuration: configuration)
        return (cleaned.text, nil)
    }
}
