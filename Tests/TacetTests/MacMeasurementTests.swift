import Foundation
import XCTest
@testable import Tacet

final class MacMeasurementTests: XCTestCase {
    func testFreshOpenIsStableWithoutAdvertisingIdentifierOrConsent() {
        let defaults = UserDefaults(suiteName: "tacet.measurement.test.\(UUID())")!
        let date = Date(timeIntervalSince1970: 1234567)
        let state = MacMeasurementState.load(defaults: defaults, hadPriorUse: false, now: date)
        XCTAssertTrue(state.isNew)
        XCTAssertNil(state.consent)
        XCTAssertNil(state.installationID)
        XCTAssertEqual(MacMeasurementState.load(defaults: defaults, hadPriorUse: true),state)
    }

    func testUpgradesAndCorruptMarkersAreNotNewInstalls() {
        let defaults = UserDefaults(suiteName: "tacet.measurement.test.\(UUID())")!
        XCTAssertFalse(MacMeasurementState.load(defaults: defaults, hadPriorUse: true).isNew)
        defaults.set(Data("corrupt".utf8),forKey: MacMeasurementState.key)
        XCTAssertFalse(MacMeasurementState.load(defaults: defaults, hadPriorUse: false).isNew)
    }

    func testConsentCreatesSeparateRandomIDAndOfflineRevocationIsDurable() {
        let defaults = UserDefaults(suiteName: "tacet.measurement.test.\(UUID())")!
        var state = MacMeasurementState.load(defaults: defaults, hadPriorUse: false)
        state.choose(false)
        XCTAssertNil(state.installationID)
        XCTAssertFalse(state.pendingRevocation)
        state.choose(true)
        let id = state.installationID
        let grant = state.grantID
        XCTAssertNotNil(id)
        state.choose(false)
        state.save(defaults: defaults)
        let loaded = MacMeasurementState.load(defaults: defaults, hadPriorUse: true)
        XCTAssertEqual(loaded.consent,false)
        XCTAssertTrue(loaded.pendingRevocation)
        XCTAssertEqual(loaded.installationID,id)
        XCTAssertEqual(loaded.firstOpen,state.firstOpen)
        state.choose(true)
        XCTAssertNotEqual(state.grantID,grant)
        XCTAssertEqual(state.installationID,id)
    }
}
