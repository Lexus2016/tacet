import Foundation

struct AccountPlan: Decodable, Equatable {
    struct Limits: Decodable, Equatable {
        let priceCents: Int
        let audioSeconds: Int?
        let textTokens: Int?
        let devices: Int?
    }

    struct Option: Decodable, Identifiable, Equatable {
        let id: String
        let priceCents: Int
        let audioSeconds: Int?

        var title: String {
            String(format: "$%.2f", Double(priceCents) / 100)
        }
    }

    struct Usage: Decodable, Equatable {
        let audioSeconds: Int
        let textTokens: Int
    }

    let plan: String
    let resetsAt: String
    let audioPeriod: String?
    let audioResetsAt: String?
    let limits: Limits
    let used: Usage
    let deviceAllowed: Bool
    let canSwitch: Bool
    let available: [Option]
    /// Set for the App Review account only: it may skip the first-run tour. / Лише для акаунта рецензента: він може пропустити знайомство.
    var review: Bool? = nil
    /// A technical account: the person skipped the email. It cannot buy a plan until an email is added.
    /// Технічний акаунт: людина пропустила пошту. Тариф купити не може, доки не додано пошту.
    var anonymous: Bool? = nil

    struct WebBilling: Decodable, Equatable {
        let checkout: Bool
        let portal: Bool
    }
    var webBilling: WebBilling? = nil

    var paidOptions: [Option] { available.filter { $0.priceCents > 0 && $0.audioSeconds != nil } }
    var audioRemaining: Int? { limits.audioSeconds.map { max(0, $0 - used.audioSeconds) } }
    // Minutes are the only allowance the user sees; the text figure is an internal abuse guard.
    // Користувач бачить лише хвилини; число для тексту — внутрішній запобіжник від зловживань.
    var hasExhaustedAllowance: Bool { plan != "paused" && audioRemaining == 0 }
    /// The free plan's minutes are granted once and never renew. / Хвилини безплатного тарифу видаються раз і не поновлюються.
    var isOneTime: Bool { audioPeriod == "once" }
    var renewalDate: Date? { isOneTime ? nil : Self.renewalDate(audioResetsAt ?? resetsAt) }

    private static func renewalDate(_ value: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
    }
}

enum AccountPlansClient {
    static func request(plan: String? = nil, session: URLSession = SharedSession.cloud) async throws -> AccountPlan {
        guard let spec = ProviderCatalog.spec(EngineID.hostedGateway), let url = spec.endpoint("account/plan"),
              let key = ProviderCatalog.key(for: spec) else {
            throw PlanError(message: String(localized: "Connect to Tacet to view your plan."))
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        spec.setHeaders(on: &request, key: key)
        if let plan {
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["plan": plan])
        }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw PlanError(message: String(localized: "Could not load the Tacet plan. Check the connection and try again."))
        }
        return try JSONDecoder().decode(AccountPlan.self, from: data)
    }

    #if os(macOS)
    static func billingURL(term: String?) async throws -> URL {
        let action = term == nil ? "portal" : "checkout"
        guard let spec = ProviderCatalog.spec(EngineID.hostedGateway),
              let url = spec.endpoint("billing/stripe/\(action)"), let key = ProviderCatalog.key(for: spec) else {
            throw PlanError(message: String(localized: "Connect to Tacet to view your plan."))
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        spec.setHeaders(on: &request, key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(term.map { ["term": $0] } ?? [:])
        let (data, response) = try await SharedSession.cloud.data(for: request)
        struct Link: Decodable { let url: URL }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let link = try? JSONDecoder().decode(Link.self, from: data).url, link.scheme == "https",
              ["checkout.stripe.com", "billing.stripe.com"].contains(link.host ?? "") else {
            throw PlanError(message: String(localized: "Unable to open billing. Refresh your plan and try again."))
        }
        return link
    }
    #endif

    private struct PlanError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
