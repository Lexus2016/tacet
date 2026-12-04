import AppTrackingTransparency
import XCTest
@testable import Tacet

@MainActor
final class MobileInstallMeasurementTests: XCTestCase {
    func testExistingInstallationDoesNotBecomeAnAdInstallOnUpdate() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: MobileConsent.key)
        MobileInstallMeasurement.recordInstallationState(defaults: defaults)
        XCTAssertFalse(MobileInstallMeasurement.isEligible(defaults: defaults))
        defaults.removeObject(forKey: MobileConsent.key)
        MobileInstallMeasurement.recordInstallationState(defaults: defaults)
        XCTAssertFalse(MobileInstallMeasurement.isEligible(defaults: defaults))
    }

    func testFreshInstallationRemainsEligibleAfterCompletingOnboarding() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        MobileInstallMeasurement.recordInstallationState(defaults: defaults)
        defaults.set(true, forKey: MobileConsent.key)
        MobileInstallMeasurement.recordInstallationState(defaults: defaults)
        XCTAssertTrue(MobileInstallMeasurement.isEligible(defaults: defaults))
    }

    func testInstallFromBuildWithLegacyMeasurementIsNotNewAfterUpdate() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // 1.0.2 recorded its own flag on a fresh install that never finished onboarding.
        defaults.set(true, forKey: "meta.installMeasurement.newInstall")
        MobileInstallMeasurement.recordInstallationState(defaults: defaults)
        XCTAssertFalse(MobileInstallMeasurement.isEligible(defaults: defaults))
    }

    func testActivationWaitsOnlyForTheTrackingAnswer() {
        XCTAssertTrue(MobileInstallMeasurement.shouldActivate(after: .authorized))
        XCTAssertTrue(MobileInstallMeasurement.shouldActivate(after: .denied))
        XCTAssertTrue(MobileInstallMeasurement.shouldActivate(after: .restricted))
        XCTAssertFalse(MobileInstallMeasurement.shouldActivate(after: .notDetermined))
    }

    func testAggregatedMeasurementIsNotDisabledAndAutomaticLoggingStaysOff() {
        let app = Bundle.main.infoDictionary ?? [:]
        XCTAssertNotEqual(app["FBSDKAemAutoSetupEnabled"] as? Bool, false)
        XCTAssertEqual(app["FacebookAutoLogAppEventsEnabled"] as? Bool, false)
        XCTAssertEqual(app["FBSDKAutoLogMetaDataEnabled"] as? Bool, false)
        XCTAssertEqual(app["FBSDKAutoLogProductImprovementEnabled"] as? Bool, false)
    }
}
