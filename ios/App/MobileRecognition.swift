import Foundation

// The host app owns the credential and all network requests.
// Ключ і мережеві запити належать основному застосунку.
enum MobileGateway {
    private static var gateway: ProviderSpec? { ProviderCatalog.spec(EngineID.hostedGateway) }
    static var isProvisioned: Bool { gateway.flatMap(ProviderCatalog.key(for:)) != nil }

    /// A saved key may have been revoked or belong to the old pilot. Check before opening the tour.
    /// Збережений ключ могли відкликати, або він лишився від пілота. Перевіряємо до початку навчання.
    static func checkAccess(key: String? = gateway.flatMap(ProviderCatalog.key(for:)),
                            send: (URLRequest) async throws -> (Data, URLResponse) = {
                                try await SharedSession.cloud.data(for: $0)
                            }) async -> Bool {
        guard let key else { return false }
        do {
            _ = try await validateAccessKey(key, send: send)
            return true
        } catch AccessError.invalidKey {
            return false
        } catch {
            // A network outage does not sign the user out or disable on-device dictation.
            // Збій мережі не скасовує вхід і не вимикає диктування на пристрої.
            return true
        }
    }

    static func requiresSignIn(_ error: Error) -> Bool {
        if case MobileDictationError.gatewayNotProvisioned = error { return true }
        if case AccessError.invalidKey = error { return true }
        if case RecognitionError.http(let status, _) = error { return status == 401 }
        return false
    }

    static var textConfiguration: CleanupConfiguration {
        CleanupConfiguration(provider: EngineID.hostedGateway, baseURL: "",
                             model: ProviderCatalog.defaultChatModel(for: EngineID.hostedGateway),
                             timeout: ProviderCatalog.gatewayRequestTimeout)
    }

    static func validateAccessKey(_ enteredKey: String,
                                  send: (URLRequest) async throws -> (Data, URLResponse) = {
                                      try await SharedSession.cloud.data(for: $0)
                                  }) async throws -> String {
        guard let key = normalizedKey(enteredKey) else { throw AccessError.invalidKey }
        guard let gateway = ProviderCatalog.spec(EngineID.hostedGateway), let url = gateway.endpoint("models") else {
            throw MobileDictationError.unavailable
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        gateway.setHeaders(on: &request, key: key)
        let (data, response) = try await send(request)
        if (response as? HTTPURLResponse)?.statusCode == 401 { throw AccessError.invalidKey }
        guard let http = response as? HTTPURLResponse, http.url == url, http.statusCode == 200,
              (try? JSONDecoder().decode(ModelList.self, from: data))?.object == "list" else {
            throw MobileDictationError.unavailable
        }
        return key
    }

    static func saveAccessKey(_ enteredKey: String) async throws {
        let key = try await validateAccessKey(enteredKey)
        try Task.checkCancellation()
        guard let gateway, Keychain.set(key, account: gateway.keychainAccount, deviceOnly: true) else { throw AccessError.storage }
    }

    private static func normalizedKey(_ value: String) -> String? {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (24...256).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return key
    }

    private struct ModelList: Decodable { let object: String }

    enum AccessError: LocalizedError {
        case invalidKey, storage

        var errorDescription: String? {
            switch self {
            case .invalidKey: String(localized: "This Tacet access key is invalid.")
            case .storage: String(localized: "The Tacet access key could not be saved.")
            }
        }
    }

    #if DEBUG
    static func provisionDevelopmentDevice() {
        guard let gateway, let variable = gateway.environmentKey,
              let value = ProcessInfo.processInfo.environment[variable],
              let key = normalizedKey(value) else { return }
        Keychain.set(key, account: gateway.keychainAccount, deviceOnly: true)
    }
    #endif
}

enum MobileDictationError: LocalizedError {
    case microphoneDenied, noInput, tooShort, unavailable
    case gatewayNotProvisioned, selectionEditFailed, consentRequired

    var errorDescription: String? {
        switch self {
        case .microphoneDenied: return String(localized: "Allow microphone access in Settings.")
        case .noInput: return String(localized: "The microphone is unavailable.")
        case .tooShort: return String(localized: "No speech was recorded. Try a longer phrase.")
        case .unavailable: return String(localized: "The Tacet gateway is unavailable. Try again.")
        case .gatewayNotProvisioned: return String(localized: "This iPhone is not connected to Tacet Gateway yet.")
        case .selectionEditFailed: return String(localized: "The voice command could not be applied. The selected text was kept.")
        case .consentRequired: return String(localized: "Agree to cloud processing in the Tacet app to use voice.")
        }
    }
}

enum MobileRecognition {
    private struct OnDeviceFailure: LocalizedError {
        let cause: Error
        var errorDescription: String? { cause.localizedDescription }
    }

    struct Result: Equatable, Sendable {
        let text: String
        var language: String? = nil
        /// Set when the on-device model produced the text because the cloud could not.
        /// Задано, коли текст дала модель на пристрої, бо хмара не змогла.
        var local: LocalFallback? = nil
    }

    /// The cloud first. The on-device model takes over only when its model is downloaded and the
    /// cloud refuses for lack of allowance or cannot be reached.
    /// Спершу хмара. Модель на пристрої підхоплює лише тоді, коли вона завантажена, а хмара
    /// відмовляє через ліміт або недосяжна.
    static func transcribe(_ clip: AudioClip, languageHint: String?, spokenLanguage: String? = nil) async throws -> Result {
        #if TACET_IOS_TINYASR
        let tinyMode = TinyASRRecognizer.selectedLanguage
        let needsWholeClipDetection = clip.duration > partDuration * 1.1
            && tinyMode == TinyASRRecognizer.automaticLanguage
        let route = OfflineRoute(spokenLanguage: spokenLanguage, languageHint: languageHint,
                                 tinyMode: tinyMode,
                                 wholeClip: needsWholeClipDetection ? clip : nil)
        #else
        let route = OfflineRoute(spokenLanguage: spokenLanguage, languageHint: languageHint)
        #endif
        return try await transcribe(clip) {
            try await transcribePart($0, languageHint: languageHint, route: route)
        }
    }

    private actor OfflineRoute {
        let spokenLanguage: String?
        let languageHint: String?
        #if TACET_IOS_TINYASR
        let tinyMode: String?
        private var wholeClip: AudioClip?
        private var detectedLanguage: String?
        private var parakeetLanguage: String?
        private var usingParakeet = false

        init(spokenLanguage: String?, languageHint: String?, tinyMode: String?, wholeClip: AudioClip?) {
            self.spokenLanguage = spokenLanguage
            self.languageHint = languageHint
            self.tinyMode = tinyMode
            self.wholeClip = wholeClip
        }

        private var fixedTinyLanguage: String? {
            tinyMode == TinyASRRecognizer.automaticLanguage ? nil : tinyMode
        }

        private var tinyReady: Bool {
            tinyMode.map(TinyASRRecognizer.shared.isConfigured(for:)) == true
        }
        #else
        init(spokenLanguage: String?, languageHint: String?) {
            self.spokenLanguage = spokenLanguage
            self.languageHint = languageHint
        }
        #endif

        var isReady: Bool {
            #if TACET_IOS_TINYASR
            if usingParakeet { return parakeetReady(for: parakeetLanguage) }
            if tinyReady { return true }
            return parakeetReady(for: fixedTinyLanguage ?? spokenLanguage)
            #else
            return parakeetReady(for: spokenLanguage)
            #endif
        }

        private func parakeetReady(for language: String?) -> Bool {
            ParakeetRecognizer.shared.isConfigured(for: language)
                && language.map(ParakeetRecognizer.supports) != false
        }

        func transcribe(_ clip: AudioClip) async throws -> Transcript {
            try Task.checkCancellation()
            #if TACET_IOS_TINYASR
            let defaultLanguage = fixedTinyLanguage ?? spokenLanguage ?? languageHint
            if usingParakeet {
                return try await ParakeetRecognizer.shared.transcribe(clip, language: parakeetLanguage)
            }
            if tinyReady, let tinyMode {
                let recognizer = TinyASRRecognizer.shared
                await ParakeetRecognizer.shared.unload()
                do {
                    try Task.checkCancellation()
                    if let wholeClip {
                        self.wholeClip = nil
                        detectedLanguage = try await recognizer.detectLanguage(wholeClip.samples)
                    }
                    return try await recognizer.transcribe(clip, language: detectedLanguage ?? tinyMode)
                } catch {
                    try Task.checkCancellation()
                    let fallbackLanguage = (error as? TinyASRLanguageError)?.fallbackLanguage
                        ?? detectedLanguage ?? defaultLanguage
                    guard !Plausibility.isNoSpeech(error), parakeetReady(for: fallbackLanguage) else { throw error }
                    usingParakeet = true
                    parakeetLanguage = fallbackLanguage
                    wholeClip = nil
                    await recognizer.unload()
                    try Task.checkCancellation()
                    return try await ParakeetRecognizer.shared.transcribe(clip, language: fallbackLanguage)
                }
            }
            #else
            let defaultLanguage = spokenLanguage ?? languageHint
            #endif
            return try await ParakeetRecognizer.shared.transcribe(clip, language: defaultLanguage)
        }
    }

    /// Long recordings go in parts: a short upload fits the time limits even on a slow mobile network,
    /// and a failure repeats one part, not everything.
    /// Довгі записи йдуть частинами: коротке передавання вкладається в ліміти часу навіть у повільній
    /// мобільній мережі, а збій повторює одну частину, а не все.
    static let partDuration: TimeInterval = 110

    static func transcribe(_ clip: AudioClip, retryDelay: Duration = .seconds(1),
                           using recognize: (AudioClip) async throws -> Result) async throws -> Result {
        let parts = clip.duration > partDuration * 1.1 ? clip.chunked(seconds: partDuration) : [clip]
        defer {
            for part in parts where part.url != clip.url { try? FileManager.default.removeItem(at: part.url) }
        }
        var results: [Result] = []
        for part in parts {
            try Task.checkCancellation()
            do {
                results.append(try await recognize(part))
            } catch where Plausibility.isNoSpeech(error) && parts.count > 1 {
                continue // A pause as long as a part. / Пауза завдовжки з частину.
            } catch where fallbackReason(for: error) == .unreachable {
                try await Task.sleep(for: retryDelay)
                results.append(try await recognize(part))
            }
        }
        guard let first = results.first else { throw RecognitionError.noSpeech }
        let spaced = first.language != "zh" && first.language != "ja"
        return Result(text: results.map(\.text).joined(separator: spaced ? " " : ""), language: first.language,
                      local: results.compactMap(\.local).first)
    }

    private static func transcribePart(_ clip: AudioClip, languageHint: String?, route: OfflineRoute) async throws -> Result {
        guard MobileGateway.isProvisioned else { throw MobileDictationError.gatewayNotProvisioned }
        if let reason = CloudAvailability.shared.blocked(), await route.isReady {
            return try await transcribeLocally(clip, route: route, reason: reason)
        }
        do {
            return try await transcribeInCloud(clip, languageHint: languageHint)
        } catch {
            guard let reason = fallbackReason(for: error), !Task.isCancelled, await route.isReady else { throw error }
            return try await transcribeLocally(clip, route: route, reason: reason)
        }
    }

    /// What to tell the user when the cloud failed and no on-device model could take over.
    /// Що сказати користувачеві, коли хмара відмовила, а модель на пристрої не змогла підхопити.
    @MainActor static func failureMessage(for error: Error, spokenLanguage: String?) -> String {
        #if TACET_IOS_TINYASR
        if fallbackReason(for: error) != nil, let mode = TinyASRRecognizer.selectedLanguage {
            return TinyASRRecognizer.shared.isConfigured(for: mode)
                ? error.localizedDescription : TinyASRLanguageError.missingPack(mode).localizedDescription
        }
        #endif
        guard let reason = fallbackReason(for: error), !ParakeetRecognizer.shared.isConfigured(for: spokenLanguage),
              spokenLanguage.map(ParakeetRecognizer.supports) != false else { return error.localizedDescription }
        return (reason == .quota ? SoloDownload.shared.startAfterLimit() : nil) ?? reason.downloadHint
    }

    static func fallbackReason(for error: Error) -> LocalFallback? {
        if case MobileDictationError.unavailable = error { return .unreachable }
        return LocalFallback.reason(for: error)
    }

    private static func transcribeLocally(_ clip: AudioClip, route: OfflineRoute,
                                          reason: LocalFallback) async throws -> Result {
        // Room for a first load in a fresh process; with the cloud's own 25 s this stays inside the
        // 55 s the keyboard waits for a result.
        // Запас на перше завантаження у свіжому процесі; разом із 25 с хмари це вкладається у 55 с,
        // які клавіатура чекає на результат.
        do {
            let result = try await validatedTranscription(timeout: 28) {
                let transcript = try await route.transcribe(clip)
                return Result(text: transcript.text, language: transcript.language, local: reason)
            }
            return Result(text: result.text, language: result.language, local: reason)
        } catch where fallbackReason(for: error) != nil {
            // A local failure must not trigger the cloud retry or download prompt.
            // Локальна помилка не має повторювати хмарний запит чи пропонувати завантаження.
            throw OnDeviceFailure(cause: error)
        }
    }

    private static func transcribeInCloud(_ clip: AudioClip, languageHint: String?) async throws -> Result {
        // A missing endpoint is a configuration fault, not an unreachable service.
        // Відсутня адреса — це помилка налаштування, а не недосяжний сервіс.
        guard let spec = ProviderCatalog.spec(EngineID.hostedGateway),
              let url = spec.endpoint("audio/transcriptions") else { throw MobileDictationError.gatewayNotProvisioned }
        let engine = CloudRecognizer(configuration: .init(
            id: spec.id, displayName: spec.name, baseURL: url,
            model: ProviderCatalog.defaultASRModel(for: spec.id), spec: spec,
            timeout: ProviderCatalog.gatewayRequestTimeout
        ))
        return try await validatedTranscription {
            do {
                let response = try await engine.transcribe(clip, language: languageHint)
                return Result(text: response.text, language: response.language)
            } catch RecognitionError.http(let status, _) where status == 401 {
                throw MobileDictationError.gatewayNotProvisioned
            } catch RecognitionError.http(let status, _) where status >= 500 {
                throw MobileDictationError.unavailable
            }
        }
    }

    static func validatedTranscription(timeout: TimeInterval = DictationBridge.recognitionTimeout,
                                        using recognize: @escaping @Sendable () async throws -> Result) async throws -> Result {
        try Task.checkCancellation()
        let result = try await withTimeout(timeout, operation: recognize)
        try Task.checkCancellation()
        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw RecognitionError.empty }
        guard Plausibility.hasSpeechText(text) else { throw RecognitionError.noSpeech }
        return Result(text: text, language: result.language)
    }
}
