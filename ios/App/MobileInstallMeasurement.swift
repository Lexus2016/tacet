import AppTrackingTransparency
import FacebookCore
import UIKit

@MainActor
enum MobileInstallMeasurement {
    private static var requesting = false
    private static var activatedThisSession = false

    // v2: from 1.0.3 a declined ATT prompt still sends an aggregated activation, so installs that
    // started on an older build must not qualify after updating.
    // v2: з 1.0.3 агрегована активація йде й після відмови ATT, тому встановлення зі старих збірок
    // після оновлення не вважаються новими.
    private static let eligibilityKey = "meta.installMeasurement.newInstall.v2"
    private static let legacyEligibilityKey = "meta.installMeasurement.newInstall"

    // Freeze eligibility before onboarding writes any preferences on a fresh install.
    // Фіксуємо стан до першого запису налаштувань майстра на новому встановленні.
    static func recordInstallationState(defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: eligibilityKey) == nil else { return }
        let existingKeys = [legacyEligibilityKey, MobileConsent.key, "onboarding.ios.version",
                            "onboarding.ios.open", "onboarding.ios.step", "keyboard.usedLayouts"]
        defaults.set(!existingKeys.contains { defaults.object(forKey: $0) != nil }, forKey: eligibilityKey)
    }

    static func isEligible(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: eligibilityKey)
    }

    // Activation waits only for the ATT answer. With permission the SDK uses Meta's tracking endpoint;
    // without it the SDK reads the denied status itself and sends an aggregated event without the
    // advertising identifier (Aggregated Event Measurement).
    // Активація чекає лише на відповідь ATT. Без дозволу SDK сам бачить відмову й надсилає
    // агреговану подію без рекламного ідентифікатора.
    nonisolated static func shouldActivate(after status: ATTrackingManager.AuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .denied, .restricted: true
        case .notDetermined: false
        @unknown default: false
        }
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
        guard shouldActivate(after: ATTrackingManager.trackingAuthorizationStatus),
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
