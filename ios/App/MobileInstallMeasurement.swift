import AppTrackingTransparency
import FacebookCore
import UIKit

@MainActor
enum MobileInstallMeasurement {
    private static var requesting = false
    private static var activatedThisSession = false

    private static let eligibilityKey = "meta.installMeasurement.newInstall"

    // Freeze eligibility before onboarding writes any preferences on a fresh install.
    // Фіксуємо стан до першого запису налаштувань майстра на новому встановленні.
    static func recordInstallationState(defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: eligibilityKey) == nil else { return }
        let existingKeys = [MobileConsent.key, "onboarding.ios.version", "onboarding.ios.open",
                            "onboarding.ios.step", "keyboard.usedLayouts"]
        defaults.set(!existingKeys.contains { defaults.object(forKey: $0) != nil }, forKey: eligibilityKey)
    }

    static func isEligible(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: eligibilityKey)
    }

    static func becameActive() async {
        guard isEligible(), !activatedThisSession, !requesting,
              UIApplication.shared.applicationState == .active,
              let id = Bundle.main.object(forInfoDictionaryKey: "FacebookAppID") as? String,
              !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }),
              let token = Bundle.main.object(forInfoDictionaryKey: "FacebookClientToken") as? String,
              !token.isEmpty, !token.hasPrefix("$(") else { return }

        requesting = true
        defer { requesting = false }
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }
        guard ATTrackingManager.trackingAuthorizationStatus == .authorized,
              UIApplication.shared.applicationState == .active else { return }

        activatedThisSession = true
        ApplicationDelegate.shared.initializeSDK()
        // Meta deduplicates installs by app ID and retries failed requests on later activations.
        // Meta враховує встановлення один раз і повторює невдалий запит при наступній активації.
        AppEvents.shared.activateApp()
    }

    static func enteredBackground() {
        activatedThisSession = false
    }
}
