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
    }

    static let longest: TimeInterval = 180
    static let startTimeout: Duration = .seconds(7)
    private static let bytesPerSecond = Int(WebAudioCapture.sampleRate) * 2

    var onEvent: ((Event) -> Void)?
    private var capture: WebAudioCapture?
    private var job: Job?
    private var audio = Data()
    private var started = false
    private var startLimit: Task<Void, Never>?
    private var processing: Task<Void, Never>?
    /// A recording whose request failed; the next tap sends it again instead of asking to repeat it aloud.
    /// Запис, запит якого не вдався; наступний дотик надсилає його ще раз, а не просить повторити вголос.
    private var unsent: (audio: Data, job: Job, until: Date)?

    var hasUnsent: Bool { unsent.map { $0.until > Date() } ?? false }

    func begin(_ job: Job, in view: UIView) {
        stopCapture()
        self.job = job
        audio = Data()
        started = false
        if let unsent, unsent.until > Date(), unsent.job.selection == job.selection,
           unsent.job.document == job.document {
            self.unsent = nil
            audio = unsent.audio
            finish()
            return
        }
        unsent = nil
        let capture = WebAudioCapture()
        self.capture = capture
        capture.onReady = { [weak capture] in capture?.start() }
        capture.onStarted = { [weak self] in
            guard let self, self.capture != nil else { return }
            started = true
            startLimit?.cancel()
            onEvent?(.recording)
        }
        capture.onAudio = { [weak self] data, _ in
            guard let self else { return }
            audio.append(data)
            if audio.count >= Int(Self.longest) * Self.bytesPerSecond { finish() }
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
        guard let job, processing == nil else { return }
        stopCapture()
        let audio = audio
        self.audio = Data()
        guard audio.count > Self.bytesPerSecond / 2 else {
            onEvent?(.failed(String(localized: "No speech was recorded. Try a longer phrase.")))
            return
        }
        onEvent?(.processing)
        processing = Task { [weak self] in
            do {
                let result = try await Self.text(for: audio, job: job)
                guard let self, !Task.isCancelled else { return }
                processing = nil
                onEvent?(.finished(result.text, warning: result.warning))
            } catch {
                guard let self, !Task.isCancelled else { return }
                processing = nil
                if case RecognitionError.http(let status, _) = error, status == 401 {
                    DictationBridge.clearVoiceGrant(token: job.grant.token)
                    onEvent?(.failed(String(localized: "Open Tacet and sign in to dictate.")))
                } else if Self.isTemporary(error) {
                    unsent = (audio, job, Date().addingTimeInterval(120))
                    onEvent?(.failed(String(localized: "Could not reach Tacet. Tap the microphone to send the recording again.")))
                } else {
                    onEvent?(.failed(error.localizedDescription))
                }
            }
        }
    }

    /// Paid plans only; the answer is remembered for ten minutes. / Лише платні тарифи; пам'ятаємо десять хвилин.
    private static var paidUntil = Date.distantPast

    /// Corrects a whole text for the wand; needs no microphone and no app.
    /// Виправляє цілий текст для палички; не потребує ні мікрофона, ні застосунку.
    func fix(_ text: String, layout: KeyboardLayout, grant: DictationBridge.VoiceGrant) {
        cancel()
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
                guard let self, !Task.isCancelled else { return }
                processing = nil
                guard let edited, edited.text != text.trimmingCharacters(in: .whitespacesAndNewlines) else {
                    onEvent?(.failed(String(localized: "No mistakes found in the text.")))
                    return
                }
                onEvent?(.finished(edited.text, warning: nil))
            } catch {
                guard let self, !Task.isCancelled else { return }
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

    func cancel() {
        stopCapture()
        processing?.cancel()
        processing = nil
        audio = Data()
        job = nil
    }

    func discardUnsent() { unsent = nil }

    private func giveUp() {
        stopCapture()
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

    static func isTemporary(_ error: Error) -> Bool {
        if error is URLError { return true }
        if case RecognitionError.http(let status, _) = error { return status >= 500 }
        return false
    }

    /// 16-bit mono PCM with a WAV header.
    static func wav(_ pcm: Data) -> Data {
        var data = Data()
        func put(_ text: String) { data.append(contentsOf: text.utf8) }
        func put32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        put("RIFF"); put32(36 + pcm.count); put("WAVEfmt "); put32(16); put16(1); put16(1)
        put32(Int(WebAudioCapture.sampleRate)); put32(bytesPerSecond); put16(2); put16(16)
        put("data"); put32(pcm.count)
        data.append(pcm)
        return data
    }

    private nonisolated static func text(for pcm: Data, job: Job) async throws -> (text: String, warning: String?) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        try await wav(pcm).write(to: url, options: .completeFileProtection)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let spec = ProviderCatalog.spec(EngineID.hostedGateway), let endpoint = spec.endpoint("audio/transcriptions") else {
            throw RecognitionError.notConfigured("Tacet")
        }
        let engine = CloudRecognizer(configuration: .init(
            id: spec.id, displayName: spec.name, baseURL: endpoint, model: ProviderCatalog.defaultASRModel(for: spec.id),
            spec: spec, timeout: ProviderCatalog.gatewayRequestTimeout))
        let language = LanguagePolicy.normalize(job.layout.speechLocale)
        let target = job.grant.translatesToLayout ? job.layout.rawValue : nil
        // With translation on or a voice command for a selection, the spoken language is unknown.
        // Коли ввімкнено переклад або це голосова команда для виділення, мова мовлення невідома.
        let transcript = try await engine.transcribe(AudioClip(url: url, duration: Double(pcm.count) / Double(Self.bytesPerSecond), samples: []),
                                                     language: target != nil || job.selection != nil ? nil : language)
        guard transcript.text.contains(where: { $0.isLetter || $0.isNumber }) else { throw RecognitionError.noSpeech }
        try Task.checkCancellation()
        let configuration = textConfiguration
        if let selection = job.selection {
            let edited = try await SelectionEditor(session: SharedSession.cloud)
                .edit(selection: selection, instruction: transcript.text, configuration: configuration)
            guard let edited, edited.text != selection.trimmingCharacters(in: .whitespacesAndNewlines) else {
                throw RecognitionError.failed(String(localized: "The voice command could not be applied. The selected text was kept."))
            }
            return (edited.text, nil)
        }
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
