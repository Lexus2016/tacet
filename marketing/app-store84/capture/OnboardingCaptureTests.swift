import XCTest
import SwiftUI
@testable import Tacet

/// Temporary capture harness for the shipping practice view, never a simulated voice result.
/// Тимчасовий засіб знімання справжнього тренувального екрана, без підставленого голосового результату.
@MainActor
final class OnboardingCaptureTests: XCTestCase {
    func testCaptureShippingTypingView() async throws {
        let configURL = URL.documentsDirectory.appendingPathComponent("store-capture-config.json")
        guard let data = try? Data(contentsOf: configURL),
              let config = try JSONSerialization.jsonObject(with: data) as? [String: String]
        else { throw XCTSkip("Capture-only harness / Лише для знімання") }
        let marker = URL.documentsDirectory.appendingPathComponent("store-capture-ready").path
        let language = config["language"] ?? "en"
        let suite = "store.capture.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(8, forKey: "onboarding.ios.step")
        let tour = MobileOnboarding(defaults: defaults)
        tour.configureTyping(layouts: [language == "uk" ? .ukrainian : .english])
        let view = MobileOnboardingView(tour: tour, session: .shared)
            .environment(\.locale, Locale(identifier: language))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        try await Task.sleep(for: .seconds(1))
        tour.configureTyping(layouts: [language == "uk" ? .ukrainian : .english])
        try Data("ready".utf8).write(to: URL(fileURLWithPath: marker))
        for _ in 0..<300 {
            if FileManager.default.fileExists(atPath: marker + ".done") { return }
            try await Task.sleep(for: .seconds(1))
        }
        XCTFail("Capture timeout / Час знімання вичерпано")
    }
}
