import StoreKit
import SwiftUI

/// Apple handles charging; the gateway verifies ownership before the app finishes a transaction.
/// Apple проводить оплату; шлюз перевіряє власника до завершення транзакції застосунком.
@MainActor
final class MobilePurchases: ObservableObject {
    static let shared = MobilePurchases()
    static let productIDs = ["ua.rawira.tacet.basic.monthly", "ua.rawira.tacet.basic.yearly",
                             "ua.rawira.tacet.pro.monthly", "ua.rawira.tacet.pro.yearly"]
    @Published private(set) var products: [Product] = []
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    @Published private(set) var notice: String?
    @Published private(set) var revision = 0
    private var listener: Task<Void, Never>?
    private var processing: [UInt64: Task<Bool, Error>] = [:]

    struct Catalog: Decodable { let appAccountToken: UUID; let products: [String] }
    private struct Reply: Decodable { struct Detail: Decodable { let code: String }; let error: Detail }
    private struct Acknowledgment: Decodable { let accepted: Bool; let active: Bool }
    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func start() {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let self else { return }
                do { _ = try await accept(result) } catch { self.error = error.localizedDescription }
            }
        }
    }

    func refreshEntitlements() async {
        start()
        guard EmailAccountClient().storedToken != nil else { return }
        do { _ = try await synchronizeTransactions() }
        catch { self.error = error.localizedDescription }
    }

    func load() async {
        guard !busy else { return }
        start()
        busy = true
        error = nil
        defer { busy = false }
        do {
            let catalog: Catalog = try await request("account")
            guard Set(catalog.products) == Set(Self.productIDs) else {
                throw Failure(message: String(localized: "Purchases are temporarily unavailable. Your current plan still works."))
            }
            products = try await Product.products(for: Self.productIDs).sorted {
                Self.productIDs.firstIndex(of: $0.id)! < Self.productIDs.firstIndex(of: $1.id)!
            }
            if products.count != Self.productIDs.count {
                throw Failure(message: String(localized: "Purchases are temporarily unavailable. Your current plan still works."))
            }
            try await synchronizeTransactions()
        } catch { self.error = error.localizedDescription }
    }

    func buy(_ product: Product) async {
        guard !busy else { return }
        busy = true
        error = nil
        notice = nil
        defer { busy = false }
        do {
            let catalog: Catalog = try await request("account")
            guard Self.productIDs.contains(product.id), catalog.products.contains(product.id) else { return }
            switch try await product.purchase(options: [.appAccountToken(catalog.appAccountToken)]) {
            case .success(let result):
                if try await accept(result) { notice = String(localized: "Purchase confirmed. Your Tacet plan is updated.") }
            case .pending:
                notice = String(localized: "Waiting for Apple to approve the purchase. Your plan will update automatically.")
            case .userCancelled: break
            @unknown default: break
            }
        } catch { self.error = error.localizedDescription }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        error = nil
        notice = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            let count = try await synchronizeTransactions()
            notice = count > 0 ? String(localized: "Purchases restored. Your Tacet plan is updated.")
                : String(localized: "No active Apple subscription found for this account.")
        } catch { self.error = error.localizedDescription }
    }

    @discardableResult
    private func synchronizeTransactions() async throws -> Int {
        var count = 0
        var seen: Set<UInt64> = []
        for await result in StoreKit.Transaction.unfinished {
            if case .verified(let transaction) = result { seen.insert(transaction.id) }
            if try await accept(result) { count += 1 }
        }
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, seen.contains(transaction.id) { continue }
            if try await accept(result) { count += 1 }
        }
        return count
    }

    private func accept(_ result: VerificationResult<StoreKit.Transaction>) async throws -> Bool {
        guard case .verified(let transaction) = result else {
            throw Failure(message: String(localized: "Apple could not verify this purchase. Try restoring purchases."))
        }
        guard Self.productIDs.contains(transaction.productID) else { return false }
        if let task = processing[transaction.id] { return try await task.value }
        let task = Task { @MainActor in
            let acknowledgment: Acknowledgment = try await request("transactions", signed: result.jwsRepresentation)
            guard acknowledgment.accepted else {
                throw Failure(message: String(localized: "Your purchase is saved by Apple. Restore purchases to update your Tacet plan."))
            }
            // Network failures leave the transaction unfinished so StoreKit delivers it again.
            // Збій мережі залишає транзакцію незавершеною, щоб StoreKit передав її повторно.
            await transaction.finish()
            revision += 1
            return acknowledgment.active
        }
        processing[transaction.id] = task
        defer { processing[transaction.id] = nil }
        return try await task.value
    }

    private func request<Value: Decodable>(_ path: String, signed: String? = nil) async throws -> Value {
        guard let spec = ProviderCatalog.spec(EngineID.hostedGateway), let key = EmailAccountClient().storedToken,
              let url = spec.endpoint("billing/apple/" + path) else {
            throw Failure(message: String(localized: "Sign in to your Tacet account to purchase or restore a subscription."))
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        spec.setHeaders(on: &request, key: key)
        if let signed {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["signedTransaction": signed])
        }
        let (data, response) = try await SharedSession.cloud.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            let code = (try? JSONDecoder().decode(Reply.self, from: data))?.error.code
            if code == "apple_account_mismatch" {
                throw Failure(message: String(localized: "This Apple subscription belongs to another Tacet account. Sign in to the original account to restore it."))
            }
            if code == "unauthorized" {
                throw Failure(message: String(localized: "Sign in to your Tacet account to purchase or restore a subscription."))
            }
            throw Failure(message: signed == nil
                ? String(localized: "Purchases are temporarily unavailable. Your current plan still works.")
                : String(localized: "Your purchase is safe with Apple. We could not update your Tacet plan. Try restoring purchases shortly."))
        }
        return try JSONDecoder().decode(Value.self, from: data)
    }
}

struct MobilePurchasesView: View {
    @ObservedObject private var store = MobilePurchases.shared
    @State private var yearly = false
    @State private var showsManagement = false
    var onPlanChanged: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            Text("Choose a plan").font(.headline)
            Picker("Billing period", selection: $yearly) {
                Text("Monthly").tag(false)
                Text("Yearly").tag(true)
            }
            .pickerStyle(.segmented)
            ForEach(store.products.filter { $0.id.hasSuffix(yearly ? ".yearly" : ".monthly") }) { product in
                VStack(alignment: .leading, spacing: 5) {
                    Text(product.id.contains(".basic.") ? "Tacet Basic" : "Tacet Pro").font(.headline)
                    if product.id.contains(".basic.") { Text("600 Ensemble minutes each month · 3 devices") }
                    else { Text("2,000 Ensemble minutes each month · 8 devices") }
                    Button {
                        Task { await store.buy(product) }
                    } label: {
                        Text(yearly ? "Subscribe for \(product.displayPrice) / year" : "Subscribe for \(product.displayPrice) / month")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(product.id)
                }
                .padding(.vertical, 4)
            }
            if store.busy { ProgressView() }
            if let error = store.error {
                Text(error).font(.footnote).foregroundStyle(.red)
                Button("Try again") { Task { await store.load() } }
            }
            if let notice = store.notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            Button("Restore purchases") { Task { await store.restore() } }
            Button("Manage Apple subscription") { showsManagement = true }
            Text("Subscriptions renew automatically until cancelled in your Apple settings. The price and period are confirmed by Apple before you pay. Annual plans include a new allowance every month. Unused monthly minutes do not roll over.")
                .font(.footnote).foregroundStyle(.secondary)
            Text("When Ensemble minutes run out, dictation continues with Tacet Solo. Your first paid month also includes your remaining free minutes.")
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                Link("Terms of use", destination: URL(string: "https://lexus2016.github.io/tacet/terms.html")!)
                Spacer()
                Link("Privacy policy", destination: URL(string: "https://lexus2016.github.io/tacet/privacy.html")!)
            }
            .font(.footnote)
        }
        .disabled(store.busy)
        .task { await store.load() }
        .onChange(of: store.revision) { _, _ in onPlanChanged() }
        .manageSubscriptionsSheet(isPresented: $showsManagement)
    }
}
