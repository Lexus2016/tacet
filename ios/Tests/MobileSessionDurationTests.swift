import XCTest
@testable import Tacet

final class MobileSessionDurationTests: XCTestCase {
    func testNewAndInvalidPreferencesUseOneHour() throws {
        let name = "test.session-duration.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(MobileSessionDuration.minutes(in: defaults), 60)
        for value in [-1, 0, 10, 16, 45, 90, Int.max] {
            defaults.set(value, forKey: MobilePreferences.sessionDurationMinutes)
            XCTAssertEqual(MobileSessionDuration.minutes(in: defaults), 60)
        }
    }

    func testEverySupportedChoiceIsReadFromItsSavedValue() throws {
        let name = "test.session-duration.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for value in [15, 30, 60] {
            defaults.set(value, forKey: MobilePreferences.sessionDurationMinutes)
            let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
            XCTAssertEqual(MobileSessionDuration.minutes(in: reopened), value)
        }
    }
}
