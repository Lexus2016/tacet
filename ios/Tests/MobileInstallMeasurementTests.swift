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
}
