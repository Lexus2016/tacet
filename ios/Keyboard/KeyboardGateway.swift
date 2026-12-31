import Foundation

// The keyboard's own small stand-ins for the app's provider catalogue, so that recognition, correction,
// translation and voice edits are the very same code and prompts as in the app. The only provider here is
// Tacet Gateway, and the only key is the grant the app left for the keyboard.
// Невеликі замінники каталогу провайдерів застосунку: розпізнавання, виправлення, переклад і голосові
// правки — той самий код і ті самі інструкції, що й у застосунку. Провайдер тут один — Tacet Gateway,
// а ключ — лише дозвіл, який застосунок залишив клавіатурі.
enum EngineID {
    static let hostedGateway = "tacetGatewayHosted"
    static let openAI = "openai"
    static func isGateway(_ id: String) -> Bool { id == hostedGateway }
    /// The keyboard has no on-device model. / Моделі на пристрої клавіатура не має.
    static func isOnDevice(_ id: String) -> Bool { false }
}

enum ProviderCapability { case transcription, chat }

struct ProviderSpec: Sendable {
    let id = EngineID.hostedGateway
    let name = "Tacet Gateway"
    let baseURL = "https://tacetapi.murable.ai/v1"
    let requiresKey = true
    let supportsChat = true

    func endpoint(_ path: String, baseURL: String? = nil) -> URL? {
        URL(string: self.baseURL + "/" + path)
    }

    func setHeaders(on request: inout URLRequest, key: String?) {
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    }
}

enum ProviderCatalog {
    static let gatewayRequestTimeout: TimeInterval = 23
    static func spec(_ id: String) -> ProviderSpec? { id == EngineID.hostedGateway ? ProviderSpec() : nil }
    static func key(for spec: ProviderSpec) -> String? { (try? DictationBridge.voiceGrant())??.token }
    static func isConfigured(_ spec: ProviderSpec) -> Bool { key(for: spec) != nil }
    static func defaultASRModel(for id: String) -> String { "tacet-transcription" }
    static func defaultChatModel(for id: String) -> String { "tacet-text" }
}

enum ProviderHealth {
    static func data(for request: URLRequest, provider: String, model: String, capability: ProviderCapability,
                     session: URLSession) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}
