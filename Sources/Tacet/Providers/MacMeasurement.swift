#if os(macOS)
import AppKit
import Foundation
import SwiftUI

/// Local first-open marker, separate from the hardware-based sign-in identity.
/// Локальна позначка першого запуску, окрема від апаратного ідентифікатора входу.
struct MacMeasurementState: Codable, Equatable {
    var firstOpen: Date
    var isNew: Bool
    var installationID: UUID?
    var grantID: UUID?
    var consent: Bool?
    var pendingRevocation = false

    static let key = "tacet.measurement.v1"

    static func load(defaults: UserDefaults, hadPriorUse: Bool, now: Date = Date()) -> Self {
        if let data = defaults.data(forKey: key), let value = try? JSONDecoder().decode(Self.self, from: data) { return value }
        // A corrupt marker is not a new installation. / Пошкоджена позначка не є новим встановленням.
        let prior = hadPriorUse || defaults.object(forKey: key) != nil
        let state = Self(firstOpen: now, isNew: !prior)
        state.save(defaults: defaults)
        return state
    }

    func save(defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    mutating func choose(_ allowed: Bool) {
        if allowed {
            if installationID == nil { installationID = UUID() }
            grantID = UUID()
            pendingRevocation = false
        } else if consent == true { pendingRevocation = true }
        consent = allowed
    }
}

@MainActor
final class MacMeasurement: ObservableObject {
    static let shared = MacMeasurement()
    @Published private(set) var state: MacMeasurementState
    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published private(set) var error = false
    private let defaults: UserDefaults
    private var work: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var timer: Timer?
    private var failures = 0
    private let client = EmailAccountClient(specification: ProviderCatalog.spec(EngineID.hostedGateway))

    /// Run before DictationController/AppSettings can write any settings.
    /// Викликати до запису налаштувань DictationController/AppSettings.
    static func bootstrap() { _ = shared }

    private init() {
        let defaults = UserDefaults.standard
        self.defaults = defaults
        let domain = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        let knownKeys = ["languageMode", "engineOrder", "hostedGatewayEnabled", "cleanupEnabled", "tacet.earlierUse",
                         "onboarding.mac.version", "onboarding.mac.step", "tacet.account.installationID", "hotkeyKeyCode"]
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let artifacts = ["Tacet", "TypeWhisper", "TypeWhisperLite"].contains { name in
            support.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) } ?? true
        }
        let signedIn = ProviderCatalog.spec(EngineID.hostedGateway).flatMap(EmailAccountClient.storedToken(for:)) != nil
        state = MacMeasurementState.load(defaults: defaults, hadPriorUse: artifacts || signedIn || knownKeys.contains { domain[$0] != nil })
    }

    func start() {
        sync()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in MacMeasurement.shared.sync() }
        }
    }

    func offerConsent() {
        guard state.consent == nil else { sync(); return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Help us measure Tacet advertising?")
        alert.informativeText = String(localized: "With your permission, Meta receives this installation’s first opening, new registration and confirmed subscription payments with amount and currency. No recordings, text, email or card details. Allowing opens your browser for an optional campaign connection. Tacet works the same if you decline. You can change this in Settings.")
        alert.addButton(withTitle: String(localized: "Allow measurement"))
        alert.addButton(withTitle: String(localized: "Not now"))
        let allowed = alert.runModal() == .alertFirstButtonReturn
        setConsent(allowed, openBrowser: allowed)
    }

    func setConsent(_ allowed: Bool, openBrowser: Bool = false) {
        work?.cancel(); retry?.cancel()
        state.choose(allowed)
        state.save(defaults: defaults)
        connected = false
        sync(openBrowser: openBrowser)
    }

    func sync(openBrowser: Bool = false) {
        guard let allowed = state.consent, let installationID = state.installationID,
              allowed || state.pendingRevocation, let token = client.storedToken else { return }
        work?.cancel(); retry?.cancel()
        let snapshot = state
        work = Task {
            busy = true
            defer { busy = false }
            do {
                struct Payload: Encodable { let installationID: UUID; let grantID: UUID?; let consent: Bool; let version = "2026-12-03"; let firstOpen: Int64; let isNew: Bool }
                let payload = try JSONEncoder().encode(Payload(installationID: installationID, grantID: snapshot.grantID, consent: allowed,
                    firstOpen: Int64(snapshot.firstOpen.timeIntervalSince1970 * 1000), isNew: snapshot.isNew))
                struct Receipt: Decodable { let installationID: UUID; let consent: Bool; let connected: Bool }
                let data = try await client.measurement("mac", payload: payload, token: token)
                try Task.checkCancellation()
                let receipt = try JSONDecoder().decode(Receipt.self, from: data)
                guard state.consent == snapshot.consent, state.installationID == installationID else { return }
                state.installationID = receipt.installationID
                if !receipt.consent { state.consent = false }
                state.pendingRevocation = false
                state.save(defaults: defaults)
                connected = receipt.connected
                error = false; failures = 0
                if openBrowser && receipt.consent {
                    let language = AppSettings.shared.uiLanguage == "system" ? Locale.preferredLanguages.first ?? "en" : AppSettings.shared.uiLanguage
                    let primary = language.lowercased().split(separator: "-").first.map(String.init) ?? "en"
                    let locale = primary == "zh" ? "zh-Hans" : primary
                    let body = try JSONEncoder().encode(["installationID": receipt.installationID.uuidString, "locale": locale])
                    let bytes = try await client.measurement("bridge",payload: body,token: token)
                    try Task.checkCancellation()
                    struct Bridge: Decodable { let url: URL }
                    let bridge = try JSONDecoder().decode(Bridge.self,from: bytes)
                    guard state.consent == true, bridge.url.scheme == "https", bridge.url.host == "lexus2016.github.io",
                          bridge.url.path.hasPrefix("/tacet/"), bridge.url.path.hasSuffix("/connect.html"),
                          bridge.url.fragment?.count == 43, bridge.url.user == nil, bridge.url.password == nil, bridge.url.port == nil else {
                        throw EmailAccountClient.Failure.malformed
                    }
                    NSWorkspace.shared.open(bridge.url)
                    for _ in 0..<30 {
                        try await Task.sleep(for: .seconds(2))
                        let status = try await client.measurement("status",payload: body,token: token)
                        try Task.checkCancellation()
                        struct Connection: Decodable { let connected: Bool }
                        if try JSONDecoder().decode(Connection.self,from: status).connected { connected = true; break }
                    }
                }
            } catch is CancellationError {
                return
            } catch EmailAccountClient.Failure.deviceLimit {
                // An account change needs a separate random identifier; never count it as a new install.
                // Зміна акаунта потребує окремого випадкового коду; це не нове встановлення.
                state.installationID = UUID()
                state.isNew = false
                state.save(defaults: defaults)
                self.error = true
                retry = Task {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled else { return }
                    sync()
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.error = true
                failures += 1
                let delay = min(900, 5 * pow(2, Double(min(failures, 8))))
                retry = Task {
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                    sync()
                }
            }
        }
    }
}

struct MacMeasurementSettings: View {
    @ObservedObject private var measurement = MacMeasurement.shared
    var body: some View {
        SoftCard(title: "Advertising measurement", systemImage: "hand.raised") {
            Toggle("Help measure advertising with Meta", isOn: Binding(get: { measurement.state.consent == true },
                set: { measurement.setConsent($0) }))
                .toggleStyle(.switch)
            Text("Optional. Share this installation’s first opening, new registration and confirmed subscription payments with Meta. Never recordings, text, email or card details. The first opening may be just before your permission. Change this choice at any time.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if measurement.state.consent == true {
                Button(LocalizedStringKey(measurement.connected ? "Reconnect campaign visit" : "Connect campaign visit")) {
                    measurement.sync(openBrowser: true)
                }
                .buttonStyle(SoftButtonStyle()).disabled(measurement.busy)
            }
            if measurement.error || measurement.state.pendingRevocation {
                Text("Waiting for a connection. Your privacy choice is saved and will be sent again.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Link("Privacy policy", destination: URL(string: "https://lexus2016.github.io/tacet/privacy.html")!)
        }
    }
}
#endif
