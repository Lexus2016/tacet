import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct EmailAccountDevice: Decodable, Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let platform: String
    let current: Bool

    var platformName: String {
        switch platform {
        case "macos": "Mac"
        case "ios": "iPhone"
        case "windows": "Windows"
        case "android": "Android"
        default: platform
        }
    }
}

struct EmailAccountClient: Sendable {
    struct Installation: Encodable, Sendable {
        let deviceID: UUID
        let deviceName: String
        let platform: String
        /// This Mac used Tacet before accounts existed. / На цьому Mac користувалися Tacet до появи акаунтів.
        var transition = false

        static let platformName: String = {
            #if os(macOS)
            return "macos"
            #else
            return "ios"
            #endif
        }()

        @MainActor static func current(defaults: UserDefaults = .standard) -> Self {
            let id = DeviceIdentity.current(defaults: defaults)
            #if os(macOS)
            let name = Self.validName(Host.current().localizedName ?? "", fallback: "Mac")
            #else
            let name = Self.validName(UIDevice.current.name, fallback: "iPhone")
            #endif
            return .init(deviceID: id, deviceName: name, platform: platformName, transition: EarlierUse.reported)
        }

        static func validName(_ name: String, fallback: String) -> String {
            let safe = name.unicodeScalars.lazy.filter { scalar in
                let category = scalar.properties.generalCategory
                return category != .control && category != .format
            }.prefix(40)
            let trimmed = String(String.UnicodeScalarView(safe)).trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? fallback : trimmed
        }
    }

    enum Verification: Equatable, Sendable {
        case connected(String)
        case replacementRequired(ticket: String, devices: [EmailAccountDevice])
    }

    enum Failure: LocalizedError, Equatable {
        case invalidEmail, invalidCode, rateLimited, unavailable, deviceNotFound, deviceLimit, unauthorized, malformed, storage, blocked, confirmationMismatch
        case deviceHasAccount, emailRequired

        var errorDescription: String? {
            switch self {
            case .invalidEmail: String(localized: "Enter a valid email address.")
            case .invalidCode: String(localized: "The code is incorrect or expired. Request a new code if needed.")
            case .rateLimited: String(localized: "Too many code requests. Wait a minute and try again.")
            case .unavailable: String(localized: "Tacet sign-in is unavailable. Try again shortly.")
            case .deviceNotFound: String(localized: "This device is no longer listed. Refresh your devices and try again.")
            case .deviceLimit: String(localized: "Device limit reached")
            case .unauthorized: String(localized: "Your Tacet sign-in expired. Sign out and sign in again.")
            case .malformed: String(localized: "Tacet returned an unexpected account response.")
            case .storage: String(localized: "The Tacet sign-in could not be updated in Keychain.")
            case .blocked: String(localized: "This Tacet account is blocked. Contact Tacet support.")
            case .confirmationMismatch: String(localized: "The email does not match this account. Nothing was deleted.")
            case .deviceHasAccount: String(localized: "This iPhone already has a Tacet account. Sign in with your email to continue.")
            case .emailRequired: String(localized: "Add your email to subscribe. Open Tacet account and sign in with your email.")
            }
        }
    }

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let specification: ProviderSpec?
    private let transport: Transport

    init(specification: ProviderSpec? = ProviderCatalog.spec(EngineID.hostedGateway),
         transport: @escaping Transport = { try await EmailAccountClient.session.data(for: $0) }) {
        self.specification = specification
        self.transport = transport
    }

    private struct Status: Decodable { let enabled: Bool; let anonymous: Bool? }
    private struct Challenge: Decodable { let challengeID: String }
    private struct Token: Decodable { let token: String }
    private struct DeviceList: Decodable { let devices: [EmailAccountDevice]; let anonymous: Bool? }
    private struct DeviceLimit: Decodable { let ticket: String; let devices: [EmailAccountDevice] }
    private struct Removed: Decodable { let ok: Bool }
    private struct ServerError: Decodable {
        struct Details: Decodable { let code: String }
        let error: Details
    }

    #if os(macOS)
    func measurement(_ route: String, payload: Data, token: String) async throws -> Data {
        guard ["mac", "bridge", "status"].contains(route) else { throw Failure.malformed }
        let (data, status) = try await request("measurement/" + route, method: "POST", body: payload, token: token)
        if status == 409 { throw Failure.deviceLimit }
        try check(status, data: data)
        return data
    }
    #endif

    /// What the gateway offers: email sign-in and, for an iPhone, continuing without an email.
    /// Що пропонує шлюз: вхід за поштою і, для iPhone, продовження без пошти.
    struct Availability: Equatable, Sendable {
        let enabled: Bool
        let canSkipEmail: Bool
    }

    func availability() async throws -> Availability {
        let (data, status) = try await request("auth/status")
        if status == 404 { return .init(enabled: false, canSkipEmail: false) }
        try check(status, data: data)
        let state = try decode(Status.self, data: data)
        return .init(enabled: state.enabled, canSkipEmail: state.enabled && state.anonymous == true)
    }

    func isEnabled() async throws -> Bool {
        try await availability().enabled
    }

    /// First run without an email: a technical account bound to this iPhone's device identifier. The
    /// identifier lives in the Keychain, so a reinstalled app finds the same account and its used minutes.
    /// Перший запуск без пошти: технічний акаунт, прив'язаний до ідентифікатора пристрою цього iPhone.
    /// Ідентифікатор лежить у Keychain, тож перевстановлений застосунок знаходить той самий акаунт.
    func continueWithoutEmail(installation: Installation) async throws -> String {
        struct Body: Encodable { let deviceID, deviceName, platform: String }
        let payload = try JSONEncoder().encode(Body(deviceID: installation.deviceID.uuidString,
                                                    deviceName: installation.deviceName, platform: installation.platform))
        let (data, status) = try await request("auth/anonymous", method: "POST", body: payload)
        try check(status, data: data)
        return try token(from: data)
    }

    func sendCode(email: String) async throws -> String {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidEmail(email) else { throw Failure.invalidEmail }
        let payload = try JSONEncoder().encode(["email": email])
        let (data, status) = try await request("auth/code", method: "POST", body: payload)
        try check(status, data: data)
        let challenge = try decode(Challenge.self, data: data).challengeID
        guard !challenge.isEmpty else { throw Failure.malformed }
        return challenge
    }

    /// `bearer` is this device's technical-account token, if it has one: the gateway then turns that account
    /// into the email account, so the used free minutes stay with it.
    /// `bearer` — токен технічного акаунта цього пристрою, якщо він є: шлюз перетворює його на акаунт із
    /// поштою, тож витрачені безплатні хвилини лишаються з ним.
    func verify(challengeID: String, code: String, installation: Installation,
                bearer: String? = nil) async throws -> Verification {
        guard Self.isValidCode(code) else { throw Failure.invalidCode }
        struct Body: Encodable {
            let challengeID, code, deviceID, deviceName, platform: String
            let transition: Bool?
        }
        let payload = try JSONEncoder().encode(Body(
            challengeID: challengeID, code: code, deviceID: installation.deviceID.uuidString,
            deviceName: installation.deviceName, platform: installation.platform,
            transition: installation.transition ? true : nil))
        let (data, status) = try await request("auth/verify", method: "POST", body: payload, token: bearer)
        if status == 409 {
            let limit = try decode(DeviceLimit.self, data: data)
            guard !limit.ticket.isEmpty else { throw Failure.malformed }
            return .replacementRequired(ticket: limit.ticket, devices: limit.devices)
        }
        try check(status, data: data)
        if (try? decode(Gift.self, data: data))?.gift == true { EarlierUse.noteGift() }
        return .connected(try token(from: data))
    }

    private struct Gift: Decodable { let gift: Bool? }

    func replace(ticket: String, deviceID: UUID) async throws -> String {
        let payload = try JSONEncoder().encode(["ticket": ticket, "replaceDeviceID": deviceID.uuidString])
        let (data, status) = try await request("auth/device", method: "POST", body: payload)
        try check(status, data: data)
        return try token(from: data)
    }

    func devices(token: String) async throws -> [EmailAccountDevice] {
        try await accountState(token: token).devices
    }

    /// The devices of the account and whether it is a technical account (no email yet).
    /// Пристрої акаунта й чи це технічний акаунт (пошти ще немає).
    struct AccountState: Equatable, Sendable {
        let devices: [EmailAccountDevice]
        let technical: Bool
    }

    func accountState(token: String) async throws -> AccountState {
        let (data, status) = try await request("account/devices", token: token)
        try check(status, data: data)
        let list = try decode(DeviceList.self, data: data)
        return .init(devices: list.devices, technical: list.anonymous == true)
    }

    func remove(deviceID: UUID, token: String) async throws {
        let (data, status) = try await request("account/devices/\(deviceID.uuidString)", method: "DELETE", token: token)
        if status == 404 { throw Failure.deviceNotFound }
        try check(status, data: data)
        guard try decode(Removed.self, data: data).ok else { throw Failure.malformed }
    }

    /// Deletes the account and everything stored for it; the email typed back confirms it.
    /// Видаляє акаунт і все збережене для нього; підтвердженням слугує повторно введена пошта.
    func deleteAccount(confirmingEmail email: String, token: String) async throws {
        struct Body: Encodable { let confirm: String }
        let (data, status) = try await request("account", method: "DELETE",
                                               body: try JSONEncoder().encode(Body(confirm: email)), token: token)
        try check(status, data: data)
        guard try decode(Removed.self, data: data).ok else { throw Failure.malformed }
    }

    /// Deletes a technical account: it has no email to type back, so a fixed word confirms it.
    /// Видаляє технічний акаунт: пошти для підтвердження немає, тож підтверджує фіксоване слово.
    func deleteTechnicalAccount(token: String) async throws {
        try await deleteAccount(confirmingEmail: "delete", token: token)
    }

    static func isValidEmail(_ email: String) -> Bool {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        return email.utf8.count <= 254 && parts.count == 2 && parts.allSatisfy { !$0.isEmpty }
            && !email.contains(where: \.isWhitespace)
    }

    /// Domains people mistype most; a near miss of one of these is offered as a correction.
    /// Найпоширеніші поштові домени; близьку до них помилку пропонуємо виправити.
    static let commonEmailDomains: Set<String> = [
        "gmail.com", "googlemail.com", "yahoo.com", "yahoo.co.in", "yahoo.in", "ymail.com", "outlook.com",
        "hotmail.com", "live.com", "msn.com", "icloud.com", "me.com", "mac.com", "aol.com", "mail.com",
        "gmx.com", "gmx.net", "gmx.de", "web.de", "proton.me", "protonmail.com", "rediffmail.com",
        "zoho.com", "yandex.ru", "ukr.net", "i.ua", "meta.ua",
    ]

    /// Suggests a corrected address when the domain is one or two typos away from a common one.
    /// A misspelled domain silently loses the sign-in code, so the user should see it before sending.
    /// Пропонує виправлену адресу, якщо домен на одну-дві помилки відрізняється від поширеного.
    static func suggestedEmail(for email: String) -> String? {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidEmail(email), let at = email.lastIndex(of: "@") else { return nil }
        let domain = email[email.index(after: at)...].lowercased()
        guard domain.count >= 4, !commonEmailDomains.contains(domain) else { return nil }
        let allowed = domain.count <= 7 ? 1 : 2
        var best: (domain: String, distance: Int)?
        var tied = false
        for candidate in commonEmailDomains {
            let distance = typoDistance(Array(domain), Array(candidate))
            guard distance <= allowed else { continue }
            if let current = best, distance >= current.distance {
                if distance == current.distance { tied = true }
                continue
            }
            best = (candidate, distance)
            tied = false
        }
        guard let best, !tied else { return nil }
        return String(email[..<at]) + "@" + best.domain
    }

    /// Edit distance that counts a swap of neighbouring letters as one typo (optimal string alignment).
    private static func typoDistance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[a.count][b.count]
    }

    static func isValidCode(_ code: String) -> Bool {
        code.utf8.count == 6 && code.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func storedToken(for specification: ProviderSpec) -> String? {
        Keychain.string(account(for: specification))
    }

    var storedToken: String? { specification.flatMap(Self.storedToken(for:)) }

    func storeToken(_ token: String?) throws {
        guard let specification, Keychain.set(token, account: Self.account(for: specification), deviceOnly: true) else {
            throw Failure.storage
        }
    }

    private static func account(for specification: ProviderSpec) -> String {
        specification.keychainAccount + ".emailAccount"
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil,
                         token: String? = nil) async throws -> (Data, Int) {
        guard let url = specification?.endpoint(path), url.scheme == "https" else { throw Failure.unavailable }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        do {
            let (data, response) = try await transport(request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.url == url else { throw Failure.malformed }
            return (data, http.statusCode)
        } catch let failure as Failure {
            throw failure
        } catch {
            try Task.checkCancellation()
            throw Failure.unavailable
        }
    }

    private func check(_ status: Int, data: Data) throws {
        guard !(200..<300).contains(status) else { return }
        let code = (try? JSONDecoder().decode(ServerError.self, from: data))?.error.code
        switch code {
        case "confirmation_required": throw Failure.confirmationMismatch
        case "device_exists": throw Failure.deviceHasAccount
        case "email_required": throw Failure.emailRequired
        case "invalid_email": throw Failure.invalidEmail
        case "invalid_code": throw Failure.invalidCode
        case "code_rate_limit": throw Failure.rateLimited
        case "device_not_found": throw Failure.deviceNotFound
        case "device_limit": throw Failure.deviceLimit
        case "account_blocked": throw Failure.blocked
        case "unauthorized": throw Failure.unauthorized
        default:
            if status == 429 { throw Failure.rateLimited }
            if status == 401 { throw Failure.unauthorized }
            throw Failure.unavailable
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, data: Data) throws -> T {
        guard let result = try? JSONDecoder().decode(type, from: data) else { throw Failure.malformed }
        return result
    }

    private func token(from data: Data) throws -> String {
        let token = try decode(Token.self, data: data).token
        guard (24...1024).contains(token.utf8.count), token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw Failure.malformed
        }
        return token
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 15
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()
}

struct EmailAccountConnection<Legacy: View>: View {
    private enum Step {
        case email
        case code(challenge: String)
        case replace(ticket: String, devices: [EmailAccountDevice])
    }

    private enum DeviceChange {
        case replace(EmailAccountDevice, ticket: String)
        case remove(EmailAccountDevice)
        case signOut

        var label: LocalizedStringKey {
            switch self {
            case .replace: "Replace device"
            case .remove: "Remove device"
            case .signOut: "Sign out"
            }
        }

        var detail: LocalizedStringKey {
            switch self {
            case .replace(let device, _): "Tacet will disconnect \(device.name) and connect this device."
            case .remove(let device): "Tacet will disconnect \(device.name) from your account."
            case .signOut: "Tacet will disconnect this device from your account."
            }
        }
    }

    let offersLegacyAccess: Bool
    @Binding var busy: Bool
    /// Why the sign-in is shown, when it is not the first run (for example, the free minutes are used up).
    /// Чому показано вхід, якщо це не перший запуск (наприклад, безплатні хвилини закінчилися).
    let notice: LocalizedStringKey?
    let onCredentialChanged: (Bool) -> Void
    @ViewBuilder let legacyAccess: () -> Legacy

    @State private var signedIn: Bool
    @State private var enabled: Bool?
    /// The gateway lets an iPhone continue without an email, and nothing is stored on this device yet.
    /// Шлюз дозволяє iPhone продовжити без пошти, а на пристрої ще нічого не збережено.
    @State private var canSkipEmail = false
    /// The stored credential belongs to a technical account: the person skipped the email.
    /// Збережений ключ належить технічному акаунту: людина пропустила пошту.
    @State private var technical = false
    @State private var step = Step.email
    @State private var email = ""
    @State private var code = ""
    @State private var devices: [EmailAccountDevice] = []
    @State private var pending: LocalizedStringKey?
    @State private var error: String?
    @State private var action: Task<Void, Never>?
    @State private var confirming: DeviceChange?
    @State private var showsConfirmation = false
    @State private var showsDeletion = false
    @State private var deletionEmail = ""
    @State private var resendAvailableAt: Date?
    @FocusState private var codeFocused: Bool

    private let client: EmailAccountClient

    init(offersLegacyAccess: Bool, busy: Binding<Bool>, client: EmailAccountClient = EmailAccountClient(),
         forceSignIn: Bool = false, notice: LocalizedStringKey? = nil,
         onCredentialChanged: @escaping (Bool) -> Void, @ViewBuilder legacyAccess: @escaping () -> Legacy) {
        self.offersLegacyAccess = offersLegacyAccess
        self.notice = notice
        _busy = busy
        self.client = client
        self.onCredentialChanged = onCredentialChanged
        self.legacyAccess = legacyAccess
        _signedIn = State(initialValue: !forceSignIn && client.storedToken != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if signedIn && !technical {
                deviceManagement
            } else {
                signIn
            }
            if let pending { ProgressView(pending).controlSize(.small) }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.borderless)
        .task(id: signedIn) {
            if signedIn {
                await perform("Loading devices…", loadDevices)
                // A technical account shows the email sign-in, which needs to know the gateway offers it.
                // Технічний акаунт показує вхід за поштою, якому треба знати, що шлюз його пропонує.
                if technical, enabled == nil { await perform("Checking sign-in…", checkAvailability) }
            } else if enabled == nil { await perform("Checking sign-in…", checkAvailability) }
        }
        .onDisappear { action?.cancel() }
        .alert("Delete your Tacet account?", isPresented: $showsDeletion) {
            // A technical account has no email to type back; the button itself is the confirmation.
            // У технічного акаунта немає пошти для підтвердження; підтверджує сама кнопка.
            if !technical {
                TextField("Account email", text: $deletionEmail)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
            }
            Button("Delete account", role: .destructive) { deleteAccount() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if technical {
                Text("This permanently deletes the Tacet account of this iPhone with its usage and free minutes. This cannot be undone.")
            } else {
                Text("This permanently deletes your account, plan, usage and device list, and signs out every device. Type the account email to confirm. This cannot be undone.")
                Text("Deleting your Tacet account does not cancel your Apple subscription. Cancel it in Apple settings before deleting your account.")
            }
        }
        .confirmationDialog("Tacet account", isPresented: $showsConfirmation, presenting: confirming) { change in
            Button(change.label, role: .destructive) { apply(change) }
        } message: { change in
            Text(change.detail)
        }
    }

    @ViewBuilder private var signIn: some View {
        if enabled == true {
            Group {
                if let notice { Text(notice).font(.subheadline) }
                if technical {
                    Text("You are using Tacet without email").font(.headline)
                    Text("Your free minutes belong to this iPhone only. Add your email to keep your account if you reinstall Tacet or change iPhone, and to subscribe.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                switch step {
                case .email:
                    Text("Sign in with your email").font(.headline)
                    Text("Your email is your account ID. There is nothing to register: Tacet sends a six-digit code right away, you enter it, and that is all.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("New Tacet accounts start with 100 free minutes of cloud dictation. No password needed.")
                        .font(.footnote).foregroundStyle(.secondary)
                    emailField
                    if let suggestion = EmailAccountClient.suggestedEmail(for: email) {
                        Button("Did you mean \(suggestion)?") { email = suggestion }
                            .accessibilityIdentifier("account-email-suggestion")
                    }
                    Button("Send code", action: sendCode)
                        .buttonStyle(.borderedProminent)
                        .disabled(!EmailAccountClient.isValidEmail(email))
                    #if os(iOS)
                    if canSkipEmail {
                        Divider()
                        Button("Continue without email", action: continueWithoutEmail)
                            .accessibilityIdentifier("account-continue-without-email")
                        Text("You get the same free minutes on this iPhone. You can add your email later; it is needed to subscribe.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    #endif
                case .code(let challenge):
                    Text("Enter your sign-in code").font(.headline)
                    Text("Check your email at \(email).").font(.footnote).foregroundStyle(.secondary)
                    codeField(challenge: challenge)
                    Button("Verify code") { verify(challenge: challenge) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!EmailAccountClient.isValidCode(code))
                    Text("No email? Check Spam and Promotions. It can take a minute.")
                        .font(.footnote).foregroundStyle(.secondary)
                    resendButton
                    Button("Use another email address", action: resetChallenge)
                case .replace(let ticket, let choices):
                    Text("Device limit reached").font(.headline)
                    Text("Choose a device to disconnect so you can sign in here.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(choices) { device in
                        deviceRow(device) { Button("Replace device") { confirm(.replace(device, ticket: ticket)) } }
                    }
                    Button("Start again", action: resetChallenge)
                }
            }.disabled(pending != nil)
            if offersLegacyAccess, case .email = step {
                DisclosureGroup("Use an existing access key", content: legacyAccess)
                    .disabled(pending != nil)
            }
            if technical {
                Button("Delete account…", role: .destructive) {
                    deletionEmail = ""
                    showsDeletion = true
                }.disabled(pending != nil)
            }
        } else if enabled == false {
            legacyAccess()
        } else if error != nil {
            Button("Try again") { run("Checking sign-in…", checkAvailability) }
                .disabled(pending != nil)
            DisclosureGroup("Use an existing access key", content: legacyAccess)
                .disabled(pending != nil)
        }
    }

    // The gateway accepts one code per address a minute; counting down avoids a dead-end error.
    // Шлюз приймає один код на адресу за хвилину; відлік замість помилки, що зупиняє людину.
    private var resendButton: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let wait = Int((resendAvailableAt?.timeIntervalSince(context.date) ?? 0).rounded(.up))
            if wait > 0 {
                Button("Resend code in \(wait) s", action: sendCode).disabled(true)
            } else {
                Button("Resend code", action: sendCode)
            }
        }
    }

    private var emailField: some View {
        TextField("Email address", text: $email)
            .textContentType(.emailAddress)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.emailAddress)
            #endif
            .textFieldStyle(.roundedBorder)
            .accessibilityIdentifier("account-email")
            .onSubmit { if EmailAccountClient.isValidEmail(email) { sendCode() } }
    }

    private func codeField(challenge: String) -> some View {
        TextField("Six-digit code", text: $code)
            .textContentType(.oneTimeCode)
            .autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .textFieldStyle(.roundedBorder)
            .accessibilityIdentifier("account-code")
            .focused($codeFocused)
            .onAppear { codeFocused = true }
            .onChange(of: code) { _, entered in
                let filtered = String(decoding: entered.utf8.filter { (48...57).contains($0) }.prefix(6), as: UTF8.self)
                if entered != filtered { code = filtered }
            }
            .onSubmit { if EmailAccountClient.isValidCode(code) { verify(challenge: challenge) } }
    }

    private var deviceManagement: some View {
        Group {
            Label("Signed in to Tacet", systemImage: "person.crop.circle.badge.checkmark").font(.headline)
            ForEach(devices) { device in
                deviceRow(device) {
                    if !device.current {
                        Button("Remove device", role: .destructive) { confirm(.remove(device)) }
                    }
                }
            }
            Button("Refresh devices") { run("Loading devices…", loadDevices) }
            Button("Sign out", role: .destructive) { confirm(.signOut) }
            Button("Delete account…", role: .destructive) {
                deletionEmail = ""
                showsDeletion = true
            }
        }.disabled(pending != nil)
    }

    private func deviceRow<T: View>(_ device: EmailAccountDevice, @ViewBuilder trailing: () -> T) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(device.name)
                if device.current { Text("This device").font(.caption).foregroundStyle(.secondary) }
                else { Text(device.platformName).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            trailing()
        }
    }

    private func checkAvailability() async throws {
        let availability = try await client.availability()
        enabled = availability.enabled
        // Offered on the first run only: a device that already holds a credential signs in by email.
        // Пропонується лише при першому запуску: пристрій, який уже має ключ, входить за поштою.
        canSkipEmail = availability.canSkipEmail && client.storedToken == nil
    }

    private func loadDevices() async throws {
        guard let token = client.storedToken else { throw EmailAccountClient.Failure.unauthorized }
        let state = try await client.accountState(token: token)
        devices = state.devices
        technical = state.technical
    }

    #if os(iOS)
    private func continueWithoutEmail() {
        run("Connecting this device…") {
            let token = try await client.continueWithoutEmail(installation: .current())
            try connect(token: token)
            technical = true
        }
    }
    #endif

    private func sendCode() {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        run("Sending code…") {
            let challenge = try await client.sendCode(email: address)
            email = address
            code = ""
            resendAvailableAt = Date().addingTimeInterval(60)
            step = .code(challenge: challenge)
            codeFocused = true
        }
    }

    private func verify(challenge: String) {
        let submittedCode = code
        run("Verifying code…") {
            switch try await client.verify(challengeID: challenge, code: submittedCode, installation: .current(),
                                           bearer: client.storedToken) {
            case .connected(let token):
                try connect(token: token)
            case .replacementRequired(let ticket, let devices):
                code = ""
                step = .replace(ticket: ticket, devices: devices)
            }
        }
    }

    private func resetChallenge() {
        code = ""
        resendAvailableAt = nil
        step = .email
        error = nil
    }

    private func connect(token: String) throws {
        try Task.checkCancellation()
        try client.storeToken(token)
        email = ""
        resetChallenge()
        technical = false
        signedIn = true
        onCredentialChanged(true)
        #if os(macOS)
        AppWindows.shared.showOnboarding()
        MacMeasurement.shared.offerConsent()
        #endif
    }

    private func deleteAccount() {
        let typed = deletionEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let isTechnical = technical
        run("Deleting account…") {
            guard let token = client.storedToken else { throw EmailAccountClient.Failure.unauthorized }
            if isTechnical { try await client.deleteTechnicalAccount(token: token) }
            else { try await client.deleteAccount(confirmingEmail: typed, token: token) }
            try Task.checkCancellation()
            try client.storeToken(nil)
            devices = []
            technical = false
            // Whoever deletes a technical account starts again, as on a fresh install.
            // Хто видаляє технічний акаунт, починає знову, як при чистому встановленні.
            canSkipEmail = isTechnical
            signedIn = false
            deletionEmail = ""
            onCredentialChanged(false)
        }
    }

    private func confirm(_ change: DeviceChange) {
        confirming = change
        showsConfirmation = true
    }

    private func apply(_ change: DeviceChange) {
        switch change {
        case .replace(let replaced, let ticket):
            run("Connecting this device…") {
                let token = try await client.replace(ticket: ticket, deviceID: replaced.id)
                try connect(token: token)
            }
        case .remove(let removed):
            run("Removing device…") {
                guard let token = client.storedToken else { throw EmailAccountClient.Failure.unauthorized }
                try await client.remove(deviceID: removed.id, token: token)
                devices.removeAll { $0.id == removed.id }
            }
        case .signOut:
            run("Signing out…") {
                if let token = client.storedToken {
                    let current = devices.first(where: \.current)?.id ?? EmailAccountClient.Installation.current().deviceID
                    do {
                        try await client.remove(deviceID: current, token: token)
                    } catch EmailAccountClient.Failure.unauthorized {
                        // The server has already revoked the credential. / Сервер уже відкликав ключ.
                    } catch EmailAccountClient.Failure.deviceNotFound {
                        // The device is already gone. / Пристрій уже видалено.
                    }
                }
                try Task.checkCancellation()
                try client.storeToken(nil)
                devices = []
                signedIn = false
                onCredentialChanged(false)
            }
        }
    }

    private func run(_ label: LocalizedStringKey, _ operation: @escaping () async throws -> Void) {
        guard pending == nil else { return }
        action = Task { await perform(label, operation, protectsSheet: true) }
    }

    private func perform(_ label: LocalizedStringKey, _ operation: () async throws -> Void,
                         protectsSheet: Bool = false) async {
        guard pending == nil, !Task.isCancelled else { return }
        pending = label
        busy = protectsSheet
        error = nil
        defer {
            pending = nil
            busy = false
        }
        do {
            try await operation()
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
