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
    @State private var corrects = true
    @State private var error: String?
    @State private var sample = ""
    @FocusState private var trying: Bool

    /// Writes over the latest saved values: the keyboard has the same switches. The practice field lets go of
    /// the keyboard, and the next tap on it shows the change.
    /// Пише поверх останніх збережених значень: у клавіатурі є ті самі перемикачі. Поле для проби відпускає
    /// клавіатуру, і наступний дотик до нього показує зміну.
    private func save(_ change: () throws -> Void) {
        do { try change(); error = nil } catch { self.error = error.localizedDescription }
        load()
        trying = false
    }

    private func load() {
        options = (try? DictationBridge.keyboardOptions()) ?? options
        corrects = (try? DictationBridge.keyboardDictionarySettings())?.correctsAutomatically ?? corrects
    }

    private func option(_ path: WritableKeyPath<KeyboardOptions, Bool>) -> Binding<Bool> {
        Binding(get: { options[keyPath: path] }, set: { value in
            save {
                var next = try DictationBridge.keyboardOptions()
                next[keyPath: path] = value
                try DictationBridge.setKeyboardOptions(next)
                if path == \.clipboardHistory, !value { DictationBridge.clearClipboard() }
            }
        })
    }

    private var correction: Binding<Bool> {
        Binding(get: { corrects }, set: { value in
            save {
                var next = try DictationBridge.keyboardDictionarySettings()
                next.automaticCorrection = value
                try DictationBridge.setKeyboardDictionarySettings(next)
            }
        })
    }

    private func toggle(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ symbol: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: symbol) }
        }
    }

    var body: some View {
        Form {
            Section {
                TextField("Try the keyboard here", text: $sample, axis: .vertical)
                    .lineLimit(2...4).focused($trying).accessibilityIdentifier("keyboard-sample")
            } footer: { Text("The same switches are on the keyboard: Actions ⊞ → Settings.") }
            if let error { Section { Text(error).foregroundStyle(.red) } }
            Section("Typing") {
                toggle("Correct words automatically", "Replaces an obvious typo when you finish a word. Delete right after brings your word back.", "checkmark.circle", correction)
                    .accessibilityIdentifier("dictionary-autocorrect")
                toggle("Space after punctuation", "Adds the space after , . ? ! : ; by itself and does not double it.", "space", option(\.smartSpacing))
                toggle("Swipe typing", "Slide your finger over the letters.", "scribble", option(\.glide))
                toggle("Symbols on held letters", "Hold a letter for a digit or a sign.", "character.textbox", option(\.symbols))
                toggle("Number row", "Digits above the letters.", "textformat.123", option(\.numberRow))
                toggle("Mix my languages", "Suggests words of your other languages with the same alphabet and does not take them for mistakes.", "globe", option(\.mixesLanguages))
            }
            Section("Voice") {
                toggle("Dictate without opening Tacet", "The keyboard records by itself. If iOS does not give it the microphone, Tacet opens as before.", "mic", option(\.dictatesInPlace))
                toggle("Translate to the keyboard language", "Turn this on only when you want a translation. Leave it off to keep the language you speak.", "character.bubble", $translatesToLayout)
            }
            Section("Clipboard") {
                toggle("Clipboard history", "Copied texts stay on this iPhone for a day, pinned ones until you remove them. Turning this off deletes them.", "list.clipboard", option(\.clipboardHistory))
            }
            Section {
                NavigationLink(value: MobileSettingsPage.dictionary) { Label("Your words and shortcuts", systemImage: "character.book.closed") }
                NavigationLink(value: MobileSettingsPage.keyboardLanguages) { Label("Set up keyboard", systemImage: "gearshape") }
            }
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
        .scrollDismissesKeyboard(.interactively)
        // While the page is open the keyboard in the practice field may change the same switches.
        // Доки сторінка відкрита, клавіатура в полі для проби може змінити ті самі перемикачі.
        .task {
            while !Task.isCancelled {
                load()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: translatesToLayout) { MobileVoiceGrant.refresh(hasAccess: MobileGateway.isProvisioned) }
    }
}
