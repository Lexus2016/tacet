import AVFoundation
import SwiftUI

@main
struct TacetMobileApp: App {
    init() {
        MobileInstallMeasurement.recordInstallationState()
        #if DEBUG
        MobileGateway.provisionDevelopmentDevice()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            SessionView()
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    Task { await MobileInstallMeasurement.becameActive() }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                    MobileInstallMeasurement.enteredBackground()
                }
                .task { await MobileInstallMeasurement.becameActive() }
        }
    }
}

private struct SessionView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session = MobileDictationSession.shared
    @State private var openedFromKeyboard = false
    @State private var settingsPath: [MobileSettingsPage] = []
    @State private var hasAccess = false
    @State private var checkingAccess = true
    @State private var showingAccess = false
    @State private var askingSoloDownload = false
    @ObservedObject private var tour = MobileOnboarding.shared
    @State private var consentGiven = MobileConsent.isGiven
    @State private var consentDeferred = false

    var body: some View {
        NavigationStack(path: $settingsPath) {
            Form {
                Section("Dictation session") {
                    MobileSessionDurationPicker { session.refreshDuration() }
                        .disabled(session.working)
                    if let deadline = session.deadline {
                        Label("Ready in the Tacet keyboard", systemImage: "mic.fill")
                            .foregroundStyle(.green)
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            if deadline <= context.date {
                                Text("Finishing your last dictation…")
                            } else {
                                let time = Duration.seconds(Int(ceil(deadline.timeIntervalSince(context.date))))
                                    .formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)))
                                Text("Session time left: \(time)").monospacedDigit()
                            }
                        }
                        if !openedFromKeyboard {
                            Text("Open a text field and tap the microphone on the Tacet keyboard.")
                        }
                        Text("Changing the duration restarts the countdown.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("End session", role: .destructive) { session.end() }
                    } else {
                        if !openedFromKeyboard {
                            activationButton
                        }
                        Text("The microphone stays ready for the selected time. Audio is kept only while you dictate.")
                    }
                    if !openedFromKeyboard, let message = session.message {
                        Text(message).foregroundStyle(.red)
                    }
                }

                Section("Privacy") {
                    Link(destination: URL(string: "https://lexus2016.github.io/tacet/privacy.html")!) {
                        Label("Privacy policy", systemImage: "hand.raised")
                    }
                    if consentGiven {
                        Button("Withdraw consent to cloud processing", role: .destructive) {
                            MobileConsent.withdraw()
                            consentGiven = false
                            consentDeferred = true
                            if session.deadline != nil { session.end() }
                        }
                    } else {
                        Button("Agree to cloud processing") {
                            consentDeferred = false
                        }
                    }
                }

                Section {
                    NavigationLink(value: MobileSettingsPage.keyboard) {
                        Label("Keyboard", systemImage: "keyboard")
                    }
                    if hasAccess, ProviderCatalog.usesPilotGateway || EmailAccountClient().storedToken != nil {
                        NavigationLink(value: MobileSettingsPage.plan) {
                            Label("Plan and usage", systemImage: "chart.bar")
                        }
                    }
                    Button { showingAccess = true } label: {
                        Label("Tacet account", systemImage: "person.crop.circle")
                    }
                } footer: {
                    Text("Dictation audio and text for voice commands are sent through Tacet Gateway.")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if openedFromKeyboard {
                    keyboardReturnPanel
                }
            }
            .navigationTitle("Tacet")
            .navigationDestination(for: MobileSettingsPage.self) { page in
                page.destination
            }
        }
        // Sign-in, consent and the tour come before anything else; plain typing needs none of them.
        // Вхід, згода й знайомство йдуть перед усім іншим; для звичайного набору вони не потрібні.
        .fullScreenCover(isPresented: .init(
            get: { checkingAccess || !hasAccess || showingAccess
                || (!consentDeferred && (!consentGiven || !tour.isComplete)) },
            set: { _ in }
        )) {
            if checkingAccess {
                ProgressView("Checking access…")
            } else if !hasAccess || showingAccess {
                MobileAccessSheet(allowsClose: hasAccess, requiresSignIn: !hasAccess,
                                  onClose: { showingAccess = false }) { connected in
                    hasAccess = connected && MobileGateway.isProvisioned
                    if session.deadline != nil { session.end() }
                    if hasAccess, openedFromKeyboard { Task { await session.enableConfigured() } }
                }
            } else if !consentGiven {
                MobileConsentView(onAgree: {
                    MobileConsent.give()
                    consentGiven = true
                }, onDecline: { consentDeferred = true })
            } else {
                MobileOnboardingView(tour: tour, session: session)
            }
        }
        .task {
            MobilePurchases.shared.start()
            let accepted = await MobileGateway.checkAccess()
            guard !Task.isCancelled else { return }
            hasAccess = accepted
            checkingAccess = false
            // A keyboard URL can arrive before the cold-launch access check completes.
            // Адреса з клавіатури може надійти до завершення перевірки входу при холодному запуску.
            if accepted, openedFromKeyboard { await session.enableConfigured() }
        }
        .onChange(of: session.needsSignIn) { _, required in
            // The same cover returns to sign-in; the saved tour step is left intact.
            // Те саме вікно повертає до входу; збережений крок навчання лишається на місці.
            if required { hasAccess = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            if session.deadline != nil,
               (event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {
                session.end(message: String(localized: "Another app interrupted the microphone. Start a new session."))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            if session.deadline != nil { session.end() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { openedFromKeyboard = false }
            if phase == .active, hasAccess { Task { await MobilePurchases.shared.refreshEntitlements() } }
        }
        // Tacet Solo downloads by itself on Wi-Fi; over mobile data the user is asked once.
        // Tacet Solo завантажується сам через Wi-Fi; через мобільну мережу питаємо користувача один раз.
        .task(id: hasAccess) {
            if hasAccess { Task { await MobilePurchases.shared.refreshEntitlements() } }
        }
        .task(id: hasAccess ? tour.usedLayouts : nil) {
            guard hasAccess else { return }
            let layouts = tour.usedLayouts.isEmpty
                ? (try? DictationBridge.keyboardLayouts()) ?? KeyboardLayout.defaults
                : Array(tour.usedLayouts)
            SoloDownload.shared.languages = Set(layouts.map(\.rawValue))
            askingSoloDownload = await SoloDownload.shared.startIfAppropriate(connected: hasAccess, canAsk: true)
        }
        .alert("Download Tacet Solo over mobile data?", isPresented: $askingSoloDownload) {
            Button("Download") { SoloDownload.shared.answerMetered(allow: true) }
            Button("Wait for Wi-Fi", role: .cancel) { SoloDownload.shared.answerMetered(allow: false) }
        } message: {
            Text("Tacet Solo keeps dictation working without a connection or when the limit is reached. The download is about 460 MB.")
        }
        .onOpenURL { url in
            guard DictationBridge.consumeWake(url) else { return }
            openedFromKeyboard = true
            settingsPath.removeAll()
            if hasAccess { Task { await session.enableConfigured() } }
            else if !checkingAccess { showingAccess = true }
        }
    }

    private var activationButton: some View {
        Button {
            if hasAccess { Task { await session.enableConfigured() } }
            else { showingAccess = true }
        } label: {
            if session.working {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Preparing session…")
                }
            } else {
                if hasAccess { Label("Enable dictation", systemImage: "mic") }
                else { Label("Connect to Tacet", systemImage: "key") }
            }
        }
        .disabled(session.working)
    }

    private var keyboardReturnPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            if session.deadline != nil {
                Label("Return to your text field", systemImage: "arrow.right")
                    .font(.headline)
                Text("Swipe right along the bottom edge of the screen, or use the system back arrow.")
                    .font(.subheadline)
                Text("If recording hasn’t started, tap the microphone on the Tacet keyboard.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                if let message = session.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                activationButton
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .accessibilityIdentifier("keyboard-activation-panel")
    }
}

struct MobileSessionDurationPicker: View {
    @AppStorage(MobilePreferences.sessionDurationMinutes) private var minutes = MobileSessionDuration.defaultMinutes
    var onChange: () -> Void

    var body: some View {
        Picker("Session duration", selection: Binding(
            get: { MobileSessionDuration.validated(minutes) }, set: { minutes = $0 }
        )) {
            ForEach(MobileSessionDuration.choices, id: \.self) { value in
                Text("\(value) minutes").tag(value)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("session-duration")
        .onChange(of: minutes) { _, _ in onChange() }
    }
}
