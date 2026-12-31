import Foundation
import Security

enum DictationBridge {
    static let recognitionTimeout: TimeInterval = 25
    static let processingTimeout = 2 * recognitionTimeout + 5
    static let wakeTimeout: TimeInterval = 45

    static func processingTimeout(for selection: String?) -> TimeInterval {
        if let selection, SelectionEditLimits.requiresExpandedBudget(selection) {
            return recognitionTimeout + SelectionEditLimits.expandedTimeout + 5
        }
        return processingTimeout
    }

    struct Command: Codable {
        /// `fix` asks the app to correct the text in `selection` (mistakes, punctuation, formatting) with
        /// no recording; the answer comes back like a dictation result.
        /// `fix` просить застосунок виправити текст із `selection` (помилки, пунктуація, форматування)
        /// без запису; відповідь повертається як результат диктування.
        enum Action: String, Codable { case start, stop, cancel, consume, fix }
        let nonce: UUID
        let time: Date
        let session: UUID
        let request: UUID
        let action: Action
        let layout: KeyboardLayout?
        let selection: String?

        init(session: UUID, request: UUID, action: Action, layout: KeyboardLayout? = nil, selection: String? = nil) {
            nonce = UUID()
            time = Date()
            self.session = session
            self.request = request
            self.action = action
            self.layout = layout
            self.selection = selection
        }
    }

    struct Status: Codable {
        enum Phase: String, Codable { case ready, recording, processing, result, error }
        let session: UUID
        let request: UUID?
        let phase: Phase
        let expires: Date
        let text: String?
        var warning: String? = nil
        /// True while dictation runs on the device instead of the cloud.
        /// True, доки диктування виконується на пристрої, а не в хмарі.
        var local: Bool? = nil
    }

    private struct Wake: Codable {
        let token: UUID
        let expires: Date
    }

    enum BridgeError: LocalizedError {
        case missingGroup
        case keychain(OSStatus)
        case selectionTooLong

        var errorDescription: String? {
            switch self {
            case .missingGroup: return "The shared dictation access group is unavailable."
            case .keychain(let status): return "The dictation connection could not open (\(status))."
            case .selectionTooLong: return SelectionEditLimits.tooLongMessage
            }
        }
    }

    static func command() throws -> Command? { try read("command") }
    static func status() throws -> Status? { try read("status") }
    static func send(_ command: Command) throws {
        try write(command, account: "command")
        BridgeSignal.post(.command)
    }
    static func publish(_ status: Status) throws { try write(status, account: "status") }
    static func clearStatus() {
        if let query = try? query("status") { SecItemDelete(query as CFDictionary) }
        BridgeSignal.post(.status)
    }
    static func keyboardLayouts() throws -> [KeyboardLayout]? { try read("keyboard-layouts") }
    static func setKeyboardLayouts(_ layouts: [KeyboardLayout]) throws {
        try write(KeyboardLayout.ordered(layouts), account: "keyboard-layouts")
    }

    static func keyboardOptions() throws -> KeyboardOptions { try read("keyboard-options") ?? KeyboardOptions() }
    static func setKeyboardOptions(_ options: KeyboardOptions) throws { try write(options, account: "keyboard-options") }

    /// What the keyboard needs to dictate by itself. The app writes it only while the user is signed in and
    /// has agreed to cloud processing, renews it whenever it is open, and removes it otherwise.
    /// Те, що потрібно клавіатурі для самостійного диктування. Застосунок записує це лише тоді, коли користувач
    /// увійшов і погодився на хмарну обробку, поновлює щоразу, коли відкритий, і прибирає в інших випадках.
    struct VoiceGrant: Codable, Equatable {
        static let lifetime: TimeInterval = 14 * 24 * 3600
        let token: String
        let expires: Date
        let translatesToLayout: Bool
    }

    static func voiceGrant() throws -> VoiceGrant? {
        let grant: VoiceGrant? = try read("voice-grant")
        return grant.flatMap { $0.expires > Date() ? $0 : nil }
    }
    static func setVoiceGrant(_ grant: VoiceGrant) throws { try write(grant, account: "voice-grant") }
    /// With `token`, only the grant that was refused is removed, not a newer one.
    /// Із `token` прибирається лише відхилений дозвіл, а не новіший.
    static func clearVoiceGrant(token: String? = nil) {
        if let token, (try? voiceGrant())??.token != token { return }
        if let query = try? query("voice-grant") { SecItemDelete(query as CFDictionary) }
    }

    /// Really deletes what has expired: reading only hides it. / Справді видаляє прострочене: читання лише ховає його.
    static func purgeExpired() {
        if let all: KeyboardDictations = try? read("keyboard-dictations"), all != all.pruned() { try? setDictations(all) }
        if let all: KeyboardClipboard = try? read("keyboard-clipboard"), all != all.pruned() { try? setClipboard(all) }
    }

    static func dictations() throws -> KeyboardDictations { (try read("keyboard-dictations") ?? KeyboardDictations()).pruned() }
    static func setDictations(_ value: KeyboardDictations) throws { try write(value.pruned(), account: "keyboard-dictations") }
    static func addDictation(_ text: String) throws {
        var all = try dictations()
        all.add(text)
        try setDictations(all)
    }

    static func clipboard() throws -> KeyboardClipboard { (try read("keyboard-clipboard") ?? KeyboardClipboard()).pruned() }
    static func setClipboard(_ value: KeyboardClipboard) throws { try write(value.pruned(), account: "keyboard-clipboard") }
    static func clearClipboard() { if let query = try? query("keyboard-clipboard") { SecItemDelete(query as CFDictionary) } }

    static func keyboardDictionarySettings() throws -> KeyboardDictionarySettings {
        let value: KeyboardDictionarySettings? = try read("keyboard-dictionary-settings")
        return try (value ?? KeyboardDictionarySettings()).validated()
    }

    static func setKeyboardDictionarySettings(_ settings: KeyboardDictionarySettings) throws {
        try write(settings.validated(), account: "keyboard-dictionary-settings")
    }

    static func keyboardLearning(_ layout: KeyboardLayout, generation: UUID) throws -> KeyboardLearnedVocabulary {
        let value: KeyboardLearnedVocabulary? = try read("keyboard-learning-\(layout.rawValue)-\(generation.uuidString)")
        guard let value, value.generation == generation else { return .init(generation: generation) }
        return value.validated()
    }

    static func setKeyboardLearning(_ value: KeyboardLearnedVocabulary, layout: KeyboardLayout) throws {
        // Settings and learning have separate writers; a reset generation invalidates delayed writes.
        // Налаштування й навчання мають окремих авторів; нове покоління скидання відкидає запізнілий запис.
        let settings = try keyboardDictionarySettings()
        guard settings.learningEnabled, settings.generation == value.generation else { return }
        let account = "keyboard-learning-\(layout.rawValue)-\(value.generation.uuidString)"
        try write(value.validated(), account: account)
        let latest = try keyboardDictionarySettings()
        if latest.generation != value.generation || !latest.learningEnabled {
            // A concurrent reset can remove this generation without touching a newer writer.
            // Одночасне скидання прибирає це покоління, не зачіпаючи записів нового.
            SecItemDelete(try query(account) as CFDictionary)
        }
    }

    static func clearKeyboardLearning() throws -> KeyboardDictionarySettings {
        var settings = try keyboardDictionarySettings()
        settings.generation = UUID()
        try setKeyboardDictionarySettings(settings)
        var listing = try query("")
        listing.removeValue(forKey: kSecAttrAccount as String)
        listing[kSecReturnAttributes as String] = true
        listing[kSecMatchLimit as String] = kSecMatchLimitAll
        var found: CFTypeRef?
        let readStatus = SecItemCopyMatching(listing as CFDictionary, &found)
        if readStatus == errSecItemNotFound { return settings }
        guard readStatus == errSecSuccess, let items = found as? [[String: Any]] else { throw BridgeError.keychain(readStatus) }
        for item in items {
            guard let account = item[kSecAttrAccount as String] as? String,
                  account.hasPrefix("keyboard-learning-") else { continue }
            let status = SecItemDelete(try query(account) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw BridgeError.keychain(status) }
        }
        return settings
    }

    static func wakeURL() throws -> URL {
        let wake = Wake(token: UUID(), expires: Date().addingTimeInterval(wakeTimeout))
        try write(wake, account: "wake")
        var parts = URLComponents()
        parts.scheme = "tacet-dictation"
        parts.host = "activate"
        parts.queryItems = [URLQueryItem(name: "token", value: wake.token.uuidString)]
        guard let url = parts.url else { throw BridgeError.missingGroup }
        return url
    }

    static func consumeWake(_ url: URL) -> Bool {
        guard url.scheme == "tacet-dictation", url.host == "activate",
              let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "token" })?.value,
              let wake: Wake = try? read("wake"), wake.token.uuidString == token,
              wake.expires > Date(), let query = try? query("wake") else { return false }
        return SecItemDelete(query as CFDictionary) == errSecSuccess
    }

    private static func query(_ account: String) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "TacetDictationAccessGroup") as? String,
              group.hasSuffix(".ua.rawira.tacet.ios.dictation"), !group.contains("$") else {
            throw BridgeError.missingGroup
        }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: group,
            kSecAttrService as String: "ua.rawira.tacet.ios.keyboard-bridge",
            kSecAttrAccount as String: account
        ]
    }

    private static func read<T: Decodable>(_ account: String) throws -> T? {
        var query = try query(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw BridgeError.keychain(status) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func write<T: Encodable>(_ value: T, account: String) throws {
        let query = try query(account)
        let data = try JSONEncoder().encode(value)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw BridgeError.keychain(status) }
        var record = query.merging(update) { _, value in value }
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let added = SecItemAdd(record as CFDictionary, nil)
        guard added == errSecSuccess else { throw BridgeError.keychain(added) }
    }
}
