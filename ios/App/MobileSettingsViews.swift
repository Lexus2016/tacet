import SwiftUI

struct MobileAccessSheet: View {
    @State private var key = ""
    @State private var checking = false
    @State private var accountBusy = false
    @State private var error: String?
    var allowsClose = true
    var requiresSignIn = false
    var notice: LocalizedStringKey? = nil
    let onClose: () -> Void
    let onCredentialChanged: (Bool) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EmailAccountConnection(offersLegacyAccess: ProviderCatalog.usesPilotGateway || hasLegacyAccess,
                                           busy: $accountBusy, forceSignIn: requiresSignIn, notice: notice,
                                           onCredentialChanged: didChangeAccount) {
                        legacyAccess
                    }
                    .disabled(checking)
                }
            }
            .navigationTitle("Tacet account")
            .toolbar {
                if allowsClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: onClose).disabled(checking || accountBusy)
                    }
                }
            }
        }
        .interactiveDismissDisabled(!allowsClose || checking || accountBusy)
    }

    private var hasLegacyAccess: Bool {
        ProviderCatalog.spec(EngineID.hostedGateway).flatMap { Keychain.string($0.keychainAccount) } != nil
    }

    private var legacyAccess: some View {
        VStack(alignment: .leading, spacing: 12) {
            SecureField("Tacet access key", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Tacet access key")
            Button(action: connect) {
                if checking { ProgressView("Checking access…") }
                else { Text("Connect") }
            }
            .disabled(checking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let error { Text(error).foregroundStyle(.red) }
            Text("Use the access key you received for this iPhone.").font(.footnote).foregroundStyle(.secondary)
        }
        .disabled(checking)
    }

    private func didChangeAccount(_ signedIn: Bool) {
        onCredentialChanged(signedIn)
        if signedIn { onClose() }
    }

    private func connect() {
        guard !checking else { return }
        checking = true
        error = nil
        Task {
            defer { checking = false }
            do {
                try await MobileGateway.saveAccessKey(key)
                key = ""
                didChangeAccount(true)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

enum MobileSettingsPage: Hashable {
    case keyboard, keyboardLanguages, dictionary, plan

    @ViewBuilder
    var destination: some View {
        switch self {
        case .keyboard: MobileKeyboardSettings()
        case .keyboardLanguages: KeyboardLanguagesView()
        case .dictionary: KeyboardDictionaryView()
        case .plan:
            Form { Section { AccountPlanView().buttonStyle(.borderless) } }
                .navigationTitle("Plan and usage")
        }
    }
}

private struct MobileKeyboardSettings: View {
    @AppStorage(MobilePreferences.translateToLayout) private var translatesToLayout = false
    @State private var options = KeyboardOptions()
    @State private var error: String?

    private func option(_ path: WritableKeyPath<KeyboardOptions, Bool>) -> Binding<Bool> {
        Binding(get: { options[keyPath: path] }, set: { value in
            var next = options
            next[keyPath: path] = value
            do {
                try DictationBridge.setKeyboardOptions(next)
                if path == \.clipboardHistory, !value { DictationBridge.clearClipboard() }
                options = next
                error = nil
            } catch { self.error = error.localizedDescription }
        })
    }

    var body: some View {
        Form {
            Section {
                NavigationLink("Set up keyboard", value: MobileSettingsPage.keyboardLanguages)
                NavigationLink("Your words and shortcuts", value: MobileSettingsPage.dictionary)
                Toggle("Translate to the keyboard language", isOn: $translatesToLayout)
            } footer: {
                Text("Turn this on only when you want a translation. Leave it off to keep the language you speak.")
            }
            Section {
                Toggle("Dictate without opening Tacet", isOn: option(\.dictatesInPlace))
            } footer: {
                Text("The keyboard records by itself. If iOS does not give it the microphone, Tacet opens as before.")
            }
            Section {
                Toggle("Swipe typing", isOn: option(\.glide))
                Toggle("Symbols on held letters", isOn: option(\.symbols))
                Toggle("Number row", isOn: option(\.numberRow))
            }
            Section {
                Toggle("Mix my languages", isOn: option(\.mixesLanguages))
            } footer: {
                Text("Suggests words of your other languages with the same alphabet and does not take them for mistakes.")
            }
            Section {
                Toggle("Clipboard history", isOn: option(\.clipboardHistory))
            } footer: {
                Text("Copied texts stay on this iPhone for a day, pinned ones until you remove them. Turning this off deletes them.")
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
            if let url = Bundle.main.url(forResource: "ATTRIBUTION", withExtension: "txt"),
               let credits = try? String(contentsOf: url, encoding: .utf8) {
                Section {
                    DisclosureGroup("More") {
                        NavigationLink("Keyboard dictionary credits") {
                            ScrollView {
                                Text(credits).frame(maxWidth: .infinity, alignment: .leading).padding()
                            }
                            .navigationTitle("Keyboard dictionary credits")
                        }
                    }
                }
            }
        }
        .navigationTitle("Keyboard")
        .task { options = (try? DictationBridge.keyboardOptions()) ?? KeyboardOptions() }
        .onChange(of: translatesToLayout) { MobileVoiceGrant.refresh(hasAccess: MobileGateway.isProvisioned) }
    }
}
