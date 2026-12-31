import AppKit
import SwiftUI

@main
struct TacetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller: DictationController

    init() {
        MacMeasurement.bootstrap()
        _controller = StateObject(wrappedValue: DictationController.shared)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(controller)
        } label: {
            Image(nsImage: controller.menuBarMark.image)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private weak var dictation: DictationController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.applyActivationPolicy()
        TacetIcon.applyToDock()
        if CLIHarness.runIfRequested() { return }
#if DEBUG
        if NSClassFromString("XCTestCase") != nil { return }
#endif

        dictation = DictationController.shared
        MacMeasurement.shared.start()
        dictation?.recoverAtLaunch()
        #if os(macOS)
        EarlierUse.recordOnce(hadActivity: HistoryStore.shared.count() > 0 || ProviderCatalog.all.contains {
            !EngineID.isGateway($0.id) && ProviderCatalog.key(for: $0) != nil
        })
        #endif
        // Tacet Solo is part of the product: fetch its model in the background once an account is connected.
        // Tacet Solo — частина продукту: завантажуємо його модель у фоні, щойно акаунт підключено.
        Task {
            let connected = ProviderCatalog.spec(EngineID.hostedGateway).flatMap(ProviderCatalog.key(for:)) != nil
            SoloDownload.shared.languages = Set([AppSettings.shared.languageOverride].compactMap { $0 })
            _ = await SoloDownload.shared.startIfAppropriate(connected: connected, canAsk: false)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(workspaceWillSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(workspaceDidWake(_:)), name: NSWorkspace.didWakeNotification, object: nil
        )
#if !DEBUG
        ProviderHealth.shared.start()
        if !ProviderCatalog.usesPilotGateway { _ = Updater.shared }
#endif

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            // Sign-in first, then the tour, then the app. / Спершу вхід, потім знайомство, потім застосунок.
            if AppSettings.shared.gatewayActivationIssue != nil {
                AppWindows.shared.showSettings()
            } else {
                AppWindows.shared.showOnboarding()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            AppWindows.shared.showSettings()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        dictation?.interruptRecording()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func workspaceWillSleep(_ notification: Notification) {
        dictation?.interruptRecording()
    }

    @objc private func workspaceDidWake(_ notification: Notification) {
        dictation?.recoverAfterWake()
    }

    static func applyActivationPolicy() {
        NSApp.setActivationPolicy(.accessory)
    }
}

@MainActor
enum TacetIcon {
    static let image: NSImage = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            return icon
        }
        return NSApp.applicationIconImage
    }()

    static func applyToDock() {
        NSApp.applicationIconImage = image
    }
}

struct MenuBarView: View {
    @EnvironmentObject private var controller: DictationController

    var body: some View {
        Group {
            Text(controller.statusNote)
            Text(controller.hotkeyHint)
            if controller.pendingCount > 0 {
                Text("Recordings waiting for text: \(controller.pendingCount). Open History")
            }
            if controller.hotkeyConflict {
                Text("Hotkey conflict, choose another in Settings")
            }

            Divider()

            Button(controller.phase == .recording ? "Stop dictation" : "Start dictation") {
                controller.toggle()
            }

            Button("Cancel recording") {
                controller.cancelRecording()
            }
            .disabled(controller.phase != .recording && controller.phase != .preparing)

            Divider()

            Button("Copy last dictation") {
                controller.copyLast()
            }

            Button(controller.pasteHotkeyAvailable
                   ? String(localized: "Paste last dictation") + "   " + DictationController.pasteShortcut
                   : String(localized: "Paste last dictation")) {
                controller.pasteLast()
            }
            .disabled(controller.phase != .idle)

            Button(controller.fixHotkeyAvailable
                   ? String(localized: "Fix text") + "   " + DictationController.fixShortcut
                   : String(localized: "Fix text")) {
                controller.fixText()
            }
            .disabled(controller.phase != .idle)

            Button("History…") {
                AppWindows.shared.showHistory()
            }

            Button("Settings…") {
                AppWindows.shared.showSettings()
            }

            Button("Check for Updates…") {
                Updater.shared.checkForUpdates()
            }

            Divider()

            Button("Quit Tacet") {
                NSApp.terminate(nil)
            }
        }
    }
}
