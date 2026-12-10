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

    struct Membership: Equatable {
        let product: String
        let next: String?
        let renews: Bool
        let end: Date?
        let isSandbox: Bool
        let paymentIssue: Bool

        var scheduled: String? { renews && next != product ? next : nil }
    }

    @Published private(set) var membership: Membership?
    @Published private(set) var canPurchase = false

    private var statusNeedsRefresh = false

    func subscriptionStatusChanged() async {
        if busy {
            statusNeedsRefresh = true
            return
        }
        // Read renewal preferences without resending every transaction.
        // Оновлюємо умови поновлення без повторної передачі всіх транзакцій.
        busy = true
        defer { endOperation() }
        do {
            let catalog: Catalog = try await request("account")
            try await readMembership(account: catalog.appAccountToken)
            canPurchase = membership == nil && Set(catalog.products) == Set(Self.productIDs)
        } catch {
            canPurchase = false
            self.error = error.localizedDescription
        }
    }

    private func endOperation() {
        busy = false
        if statusNeedsRefresh {
            statusNeedsRefresh = false
            Task { await subscriptionStatusChanged() }
        }
    }

    private func readMembership(account: UUID, purchased: String? = nil) async throws {
        guard let group = products.first?.subscription else {
            throw Failure(message: String(localized: "Purchases are temporarily unavailable. Your current plan still works."))
        }
        membership = try await Self.membershipAfterChange(in: group, account: account) { status in
            purchased == nil || status?.product == purchased
        }
    }

    // Apple may deliver a verified purchase before the group publishes its new state.
    // Apple може підтвердити покупку до оновлення стану групи передплат.
    static func membershipAfterChange(in group: Product.SubscriptionInfo, account: UUID,
                                      until matches: (Membership?) -> Bool) async throws -> Membership? {
        var status = try await membership(in: group, account: account)
        for _ in 0..<15 {
            if matches(status) { break }
            try await Task.sleep(for: .milliseconds(150))
            status = try await membership(in: group, account: account)
        }
        return status
    }

    static func membership(in group: Product.SubscriptionInfo, account: UUID) async throws -> Membership? {
        var current: (Date, Membership)?
        for status in try await group.status {
            guard [.subscribed, .inGracePeriod, .inBillingRetryPeriod].contains(status.state) else { continue }
            guard case .verified(let tx) = status.transaction,
                  case .verified(let renewal) = status.renewalInfo else {
                throw Failure(message: String(localized: "Apple could not verify this purchase. Try restoring purchases."))
            }
            guard !tx.isUpgraded, tx.revocationDate == nil, Self.productIDs.contains(tx.productID) else { continue }
            guard tx.appAccountToken == account else {
                throw Failure(message: String(localized: "This Apple subscription belongs to another Tacet account. Sign in to the original account to restore it."))
            }
            if current.map({ tx.purchaseDate > $0.0 }) ?? true {
                current = (tx.purchaseDate, Membership(product: tx.productID, next: renewal.autoRenewPreference,
                    renews: renewal.willAutoRenew, end: renewal.gracePeriodExpirationDate ?? tx.expirationDate,
                    isSandbox: tx.environment == .sandbox, paymentIssue: status.state != .subscribed))
            }
        }
        return current?.1
    }

    struct Catalog: Decodable { let appAccountToken: UUID; let products: [String] }
    private struct Reply: Decodable { struct Detail: Decodable { let code: String }; let error: Detail }
    private struct Acknowledgment: Decodable { let accepted: Bool; let active: Bool; let product: String }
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
        canPurchase = false
        membership = nil
        defer { endOperation() }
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
            try await readMembership(account: catalog.appAccountToken)
            try await synchronizeTransactions()
            canPurchase = membership == nil
        } catch { self.error = error.localizedDescription }
    }

    func buy(_ product: Product) async {
        guard !busy, canPurchase, membership == nil else { return }
        busy = true
        error = nil
        notice = nil
        defer { endOperation() }
        do {
            let catalog: Catalog = try await request("account")
            canPurchase = false
            guard Self.productIDs.contains(product.id), catalog.products.contains(product.id) else {
                throw Failure(message: String(localized: "Purchases are temporarily unavailable. Your current plan still works."))
            }
            try await readMembership(account: catalog.appAccountToken)
            guard membership == nil else { return }
            switch try await product.purchase(options: [.appAccountToken(catalog.appAccountToken)]) {
            case .success(let result):
                let activated = try await accept(result)
                try await readMembership(account: catalog.appAccountToken, purchased: product.id)
                notice = activated && membership?.product == product.id
                    ? String(localized: "Purchase confirmed. Your Tacet plan is updated.")
                    : String(localized: "Apple recorded your purchase. Check your subscription status before trying again.")
            case .pending:
                notice = String(localized: "Waiting for Apple to approve the purchase. Your plan will update automatically.")
            case .userCancelled: canPurchase = membership == nil
            @unknown default: throw Failure(message: String(localized: "Check your subscription status with Apple."))
            }
        } catch { self.error = error.localizedDescription }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        error = nil
        notice = nil
        defer { endOperation() }
        do {
            try await AppStore.sync()
            let count = try await synchronizeTransactions()
            let catalog: Catalog = try await request("account")
            try await readMembership(account: catalog.appAccountToken)
            canPurchase = membership == nil && Set(catalog.products) == Set(Self.productIDs)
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
            return acknowledgment.active && acknowledgment.product == transaction.productID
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
            if code == "email_required" {
                throw Failure(message: String(localized: "Add your email to subscribe. Open Tacet account and sign in with your email."))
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
    @State private var actionResult: String?
    @State private var feedbackTitle: LocalizedStringKey = "Purchase"

    private func productName(_ id: String) -> String {
        let plan = id.contains(".basic.") ? "Tacet Basic" : "Tacet Pro"
        let term = id.hasSuffix(".yearly") ? String(localized: "Yearly") : String(localized: "Monthly")
        return "\(plan) · \(term)"
    }

    var onPlanChanged: () -> Void

    var body: some View {
        Form {
            if let member = store.membership {
                Section("Apple subscription") {
                    LabeledContent(member.paymentIssue ? "Subscription" : "Current subscription") {
                        Text(productName(member.product))
                    }
                    if member.isSandbox {
                        Text("Apple test subscription. No charge. Test periods are shorter.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if member.paymentIssue {
                        Text("Check your payment method in Apple subscription settings.")
                    } else if let end = member.end {
                        LabeledContent(member.renews ? "Renews on" : "Access until") {
                            Text(end, format: .dateTime.day().month().year().hour().minute())
                        }
                    }
                    if !member.paymentIssue, let next = member.scheduled {
                        LabeledContent("At next renewal") { Text(productName(next)) }
                    }
                    Button("Change plan with Apple") { showsManagement = true }
                        .accessibilityIdentifier("manage-subscription")
                }
            } else if store.canPurchase {
                Section("Choose a plan") {
                    Picker("Billing period", selection: $yearly) {
                        Text("Monthly").tag(false)
                        Text("Yearly").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                ForEach(store.products.filter { $0.id.hasSuffix(yearly ? ".yearly" : ".monthly") }) { product in
                    Section {
                        MobilePurchaseOption(
                            name: product.id.contains(".basic.") ? "Tacet Basic" : "Tacet Pro",
                            details: product.id.contains(".basic.")
                                ? "600 Ensemble minutes each month · 3 devices" : "2,000 Ensemble minutes each month · 8 devices",
                            subscription: yearly ? "Subscribe for \(product.displayPrice) / year" : "Subscribe for \(product.displayPrice) / month",
                            productID: product.id
                        ) {
                            Task {
                                await store.buy(product)
                                feedbackTitle = "Purchase"
                                actionResult = store.error ?? store.notice
                            }
                        }.disabled(store.busy)
                    }
                }
            }
            Section {
                if store.busy { ProgressView() }
                if let error = store.error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                    Button("Try again") { Task { await store.load() } }
                }

                Button("Restore purchases") {
                    Task {
                        feedbackTitle = "Restore purchases"
                        await store.restore()
                        actionResult = store.error ?? store.notice
                    }
                }
                .disabled(store.busy)
                .accessibilityIdentifier("restore-purchases")
                if store.membership == nil {
                    Button("Manage Apple subscription") { showsManagement = true }
                        .disabled(store.busy)
                        .accessibilityIdentifier("manage-subscription")
                }
            }
            Section {
                Text("Subscriptions renew automatically until cancelled in your Apple settings. The price and period are confirmed by Apple before you pay. Annual plans include a new allowance every month. Unused monthly minutes do not roll over.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("When Ensemble minutes run out, dictation continues with Tacet Solo. Your first paid month also includes your remaining free minutes.")
                    .font(.footnote).foregroundStyle(.secondary)
                Link("Terms of use", destination: URL(string: "https://lexus2016.github.io/tacet/terms.html")!)
                    .accessibilityIdentifier("purchase-terms")
                Link("Privacy policy", destination: URL(string: "https://lexus2016.github.io/tacet/privacy.html")!)
                    .accessibilityIdentifier("purchase-privacy")
            }
        }
        // Each action has its own row; a restore tap must never activate a legal link.
        // Кожна дія має окремий рядок; відновлення не повинно відкривати правові посилання.
        .buttonStyle(.borderless)

        .task { await store.load() }
        .task {
            for await _ in Product.SubscriptionInfo.Status.updates {
                await store.subscriptionStatusChanged()
            }
        }
        .onChange(of: showsManagement) { _, open in
            if !open { Task { await store.subscriptionStatusChanged(); await store.refreshEntitlements(); onPlanChanged() } }
        }
        .onChange(of: store.revision) { _, _ in onPlanChanged() }
        .manageSubscriptionsSheet(isPresented: $showsManagement)
        .alert(feedbackTitle, isPresented: Binding(
            get: { actionResult != nil }, set: { if !$0 { actionResult = nil } }
        )) {
            Button("OK", role: .cancel) { actionResult = nil }
        } message: {
            Text(actionResult ?? "")
        }
    }
}

/// Let localized plan text grow vertically, including at accessibility text sizes.
/// Даємо перекладеному опису тарифу рости по висоті, зокрема зі збільшеним шрифтом.
struct MobilePurchaseOption: View {
    let name: String
    let details: LocalizedStringKey
    let subscription: LocalizedStringKey
    let productID: String
    var purchase: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.headline)
            Text(details)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: purchase) {
                Text(subscription)
                    .multilineTextAlignment(.center)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 24)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier(productID)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
    }
}
