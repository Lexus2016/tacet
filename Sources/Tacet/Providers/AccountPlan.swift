import SwiftUI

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

/// How a screen inside a settings page asks the app to open the email sign-in.
/// Як екран усередині налаштувань просить застосунок відкрити вхід за поштою.
private struct RequestEmailSignInKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var requestEmailSignIn: (() -> Void)? {
        get { self[RequestEmailSignInKey.self] }
        set { self[RequestEmailSignInKey.self] = newValue }
    }
}

struct AccountPlanView: View {
    @Environment(\.locale) private var locale
    @Environment(\.requestEmailSignIn) private var requestEmailSignIn
    @State private var info: AccountPlan?
    @State private var pending = false
    #if os(macOS)
    @Environment(\.openURL) private var openURL
    @State private var openingBilling = false
    #endif
    @State private var quietInProgress = false
    @State private var refreshGeneration = 0
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let info {
                LabeledContent("Active plan") { Text(planTitle(info)) }
                if info.anonymous == true { emailNotice }
                if info.plan == "paused" {
                    Text("Dictation and text processing are paused.").foregroundStyle(.secondary)
                } else if let limit = info.limits.audioSeconds, limit > 0, let remaining = info.audioRemaining {
                    let title: LocalizedStringKey = info.isOneTime ? "Tacet Ensemble remaining" : "Tacet Ensemble remaining this month"
                    LabeledContent(title) {
                        let available = Duration.seconds(remaining).formatted(.time(pattern: .hourMinuteSecond))
                        let total = Duration.seconds(limit).formatted(.time(pattern: .hourMinuteSecond))
                        Text("\(available) of \(total)").monospacedDigit()
                    }
                    ProgressView(value: Double(remaining), total: Double(limit))
                        .accessibilityLabel(Text(title))
                } else {
                    LabeledContent("Dictation remaining") { Text("Unlimited") }
                }
                if info.plan != "paused" {
                    if info.hasExhaustedAllowance {
                        exhaustedAllowance(info)
                        if info.canSwitch {
                            Text("Test plans · No charges").font(.caption).foregroundStyle(.secondary)
                            paidPlanMenu(info)
                        }
                    }
                    if info.plan == "basic", let end = EarlierUse.giftEnd() {
                        LabeledContent("Gift for moving to the new Tacet") { Text(end, format: .dateTime.day().month().year()) }
                    }
                    if let reset = info.renewalDate {
                        LabeledContent("Minute allowance period ends") { Text(reset, format: .dateTime.day().month().year().hour().minute()) }
                    }
                }
                if let devices = info.limits.devices {
                    LabeledContent("Connected device limit") { Text(devices.formatted()) }
                }
                if !info.deviceAllowed {
                    Text("This device exceeds the plan device limit.").foregroundStyle(.red)
                }
                #if os(macOS)
                if let billing = info.webBilling {
                    if billing.checkout {
                        Menu("Choose a subscription") {
                            Button("Basic · $4.99/month") { openBilling("basic_month") }
                            Button("Basic · $39.99/year") { openBilling("basic_year") }
                            Button("Pro · $9.99/month") { openBilling("pro_month") }
                            Button("Pro · $79.99/year") { openBilling("pro_year") }
                        }.disabled(openingBilling)
                    }
                    if billing.portal {
                        Button("Manage subscription") { openBilling(nil) }.disabled(openingBilling)
                    }
                }
                #endif
                if info.canSwitch {
                    Divider()
                    if !info.hasExhaustedAllowance {
                        Text("Test plans · No charges").font(.caption).foregroundStyle(.secondary)
                    }
                    if info.plan == "free" {
                        Button("Turn off free mode") { select("paused") }
                    } else {
                        Button("Return to free mode") { select("free") }
                    }
                    if !info.hasExhaustedAllowance { paidPlanMenu(info) }
                    if info.plan != "unlimited" {
                        Button("Try unlimited mode") { select("unlimited") }
                    }
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            if pending { ProgressView().controlSize(.small) }
            if info == nil && !pending { Button("Check now") { select(nil) } }
            #if os(iOS)
            // A technical account buys nothing: the purchase must belong to an account that can be signed in to again.
            // Технічний акаунт нічого не купує: покупка має належати акаунту, до якого можна повернутися.
            if info?.anonymous != true {
                NavigationLink("Tacet plans") {
                    MobilePurchasesView { Task { await load() } }
                        .navigationTitle("Tacet plans")
                }
            }
            #endif
            OnDeviceDictationView()
        }
        .disabled(pending)
        .task {
            await load()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(8)) } catch { break }
                await load()
            }
        }
    }

    #if os(macOS)
    private func openBilling(_ term: String?) {
        guard !openingBilling else { return }
        openingBilling = true
        Task {
            defer { openingBilling = false }
            do { openURL(try await AccountPlansClient.billingURL(term: term)) }
            catch { self.error = error.localizedDescription }
        }
    }
    #endif

    private func paidPlanMenu(_ info: AccountPlan) -> some View {
        Menu("Try a paid plan") {
            ForEach(info.paidOptions) { option in
                Button("\(option.title) · \((option.audioSeconds ?? 0) / 60) min") { select(option.id) }
                    .disabled(info.plan == option.id)
            }
        }
    }

    @ViewBuilder
    private var emailNotice: some View {
        Text("Add your email to keep your account if you reinstall Tacet or change iPhone, and to subscribe. The email is only your account ID: a code arrives right away.")
            .font(.footnote).foregroundStyle(.secondary)
        if let requestEmailSignIn {
            Button("Add email", action: requestEmailSignIn)
        }
    }

    @ViewBuilder
    private func exhaustedAllowance(_ info: AccountPlan) -> some View {
        allowanceNotice(info.isOneTime ? "Free Tacet Ensemble minutes used" : "Tacet Ensemble minutes for this month used",
                        reset: info.renewalDate)
        Text("Dictation continues with Tacet Solo.").font(.footnote).foregroundStyle(.secondary)
    }

    private func allowanceNotice(_ title: LocalizedStringKey, reset: Date?) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                if let reset {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let seconds = max(0, Int(reset.timeIntervalSince(context.date)))
                        if seconds < 60 {
                            Text("Renews in less than a minute").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            let remaining = Duration.seconds(seconds).formatted(
                                .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2).locale(locale))
                            Text("Renews in \(remaining)").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } icon: {
            Image(systemName: "clock")
        }
    }

    private func select(_ plan: String?) {
        Task { await load(plan, showProgress: true) }
    }

    private func load(_ plan: String? = nil, showProgress: Bool = false) async {
        let visible = showProgress || info == nil
        guard !pending, visible || !quietInProgress else { return }
        if visible {
            refreshGeneration += 1
            pending = true
            error = nil
        } else {
            quietInProgress = true
        }
        let generation = refreshGeneration
        defer {
            if visible { pending = false }
            else { quietInProgress = false }
        }
        do {
            let incoming = try await AccountPlansClient.request(plan: plan)
            try Task.checkCancellation()
            guard generation == refreshGeneration else { return }
            if incoming != info { info = incoming }
            #if os(macOS)
            // A connected account is the moment Tacet Solo may start downloading, also right after sign-in.
            // Підключений акаунт — момент, коли Tacet Solo може почати завантажуватися, зокрема одразу після входу.
            _ = await SoloDownload.shared.startIfAppropriate(connected: true, canAsk: false)
            #endif
        } catch is CancellationError {
        } catch {
            if visible { self.error = error.localizedDescription }
        }
    }

    private func planTitle(_ info: AccountPlan) -> String {
        switch info.plan {
        case "free": String(localized: "Free")
        case "paused": String(localized: "Paused")
        case "basic": "Tacet Basic"
        case "pro": "Tacet Pro"
        case "unlimited": String(localized: "Unlimited") + " · " + (info.available.first { $0.id == "unlimited" }?.title ?? "")
        default: info.available.first { $0.id == info.plan }?.title ?? info.plan
        }
    }
}

/// Download and removal of the on-device dictation model, the fallback for an exhausted
/// allowance or an unreachable service. TinyASR is downloaded only on request.
/// Завантаження й вилучення моделі диктування на пристрої — запасного варіанта на випадок
/// вичерпаного ліміту чи недосяжного сервісу. TinyASR завантажується лише за запитом.
struct OnDeviceDictationView: View {
    @ObservedObject private var solo = SoloDownload.shared
    @State private var confirmRemoval = false

    #if os(macOS) || TACET_IOS_TINYASR
    @AppStorage(TinyASRRecognizer.languageKey) private var tinyLanguage = ""
    #if os(macOS)
    @ObservedObject private var settings = AppSettings.shared
    #endif
    @State private var changingTinyPackage = false
    @State private var tinyError: String?
    @State private var confirmTinyRemoval = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text("Tacet Solo").font(.subheadline.weight(.semibold))
            Text("When Tacet Ensemble minutes run out or the service cannot be reached, dictation continues with Tacet Solo on this device. Accuracy is lower, and correction, translation and voice edits need Tacet Ensemble.")
                .font(.footnote).foregroundStyle(.secondary)
            #if os(macOS) || TACET_IOS_TINYASR
            Picker("Tacet Solo model", selection: $tinyLanguage) {
                Text(verbatim: "Parakeet").tag("")
                Text("TinyASR · Automatic").tag(TinyASRRecognizer.automaticLanguage)
                ForEach(TinyASRRecognizer.languages, id: \.self) { code in
                    let language = Locale.current.localizedString(forLanguageCode: code) ?? code
                    Text(verbatim: "TinyASR · " + language).tag(code)
                }
            }
            .disabled(changingTinyPackage)
            .onChange(of: tinyPackageLanguage) { _, _ in tinyError = nil }

            if TinyASRRecognizer.isSelectableLanguage(tinyLanguage) {
                Text(tinyLanguage == TinyASRRecognizer.automaticLanguage
                    ? "TinyASR detects the language of each recording using the downloaded language packs."
                    : tinyFixedLanguageDescription)
                    .font(.footnote).foregroundStyle(.secondary)
                tinyPackageControls
            } else {
                parakeetPackageControls
            }
            #else
            parakeetPackageControls
            #endif
        }
    }

    @ViewBuilder private var parakeetPackageControls: some View {
        switch solo.phase {
        case .absent:
            Button("Download Tacet Solo (about 460 MB)") { solo.download() }
        case .downloading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(solo.preparingLanguage ? "Preparing language support…" : "Downloading Tacet Solo…").font(.footnote)
            }
        case .ready:
            HStack {
                Label("Tacet Solo is ready", systemImage: "checkmark.circle")
                Spacer()
                Button("Remove Tacet Solo", role: .destructive) { confirmRemoval = true }
                    .buttonStyle(.borderless)
                    .confirmationDialog("Remove Tacet Solo", isPresented: $confirmRemoval, titleVisibility: .visible) {
                        Button("Remove Tacet Solo", role: .destructive) { solo.remove() }
                        Button("Cancel", role: .cancel) {}
                    }
            }
        }
        if let error = solo.error { Text(error).font(.caption).foregroundStyle(.red) }
    }

    #if os(macOS) || TACET_IOS_TINYASR
    private var tinyFixedLanguageDescription: LocalizedStringKey {
        #if os(macOS)
        "TinyASR uses this language when dictation is set to Auto."
        #else
        "TinyASR uses this language for on-device dictation."
        #endif
    }

    private var tinyPackageLanguage: String {
        #if os(macOS)
        if tinyLanguage == TinyASRRecognizer.automaticLanguage { return tinyLanguage }
        return TinyASRRecognizer.language(override: settings.languageOverride, selected: tinyLanguage) ?? tinyLanguage
        #else
        return tinyLanguage
        #endif
    }

    @ViewBuilder private var tinyPackageControls: some View {
        let bytes = TinyASRRecognizer.shared.downloadBytes(for: tinyPackageLanguage)
        if changingTinyPackage {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Downloading Tacet Solo…").font(.footnote)
            }
        } else {
            HStack {
                if bytes > 0 {
                    Button(tinyPackageLanguage == TinyASRRecognizer.automaticLanguage
                           ? "Download missing languages" : "Download TinyASR") { updateTinyPackage(remove: false) }
                    Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary))
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Label("Tacet Solo is ready", systemImage: "checkmark.circle")
                }
                Spacer()
                if TinyASRRecognizer.shared.hasDownloadedAssets {
                    Button("Remove TinyASR", role: .destructive) { confirmTinyRemoval = true }
                        .buttonStyle(.borderless)
                        .confirmationDialog("Remove TinyASR", isPresented: $confirmTinyRemoval, titleVisibility: .visible) {
                            Button("Remove TinyASR", role: .destructive) { updateTinyPackage(remove: true) }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            }
        }
        if let tinyError { Text(tinyError).font(.caption).foregroundStyle(.red) }
    }

    private func updateTinyPackage(remove: Bool) {
        let language = tinyPackageLanguage
        changingTinyPackage = true
        tinyError = nil
        Task {
            defer { changingTinyPackage = false }
            do {
                if remove {
                    try await TinyASRRecognizer.shared.remove()
                } else {
                    try await TinyASRRecognizer.shared.download(for: language)
                }
            } catch {
                tinyError = error.localizedDescription
            }
        }
    }
    #endif
}
