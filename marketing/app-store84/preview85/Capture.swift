import SwiftUI
import UIKit
import Speech

// Capture-only entry point, outside the shipping targets. The exercise and Solo
// recognizer are production code. The input is a prerecorded, fictional sentence.
// Точка входу лише для знімання. Екран вправи й розпізнавач Solo взято з продукту.
// На вхід подається запис вигаданої фрази.
@main struct PreviewCapture: App {
    private let step: Int
    @StateObject private var tour: MobileOnboarding

    init() {
        let environment = ProcessInfo.processInfo.environment
        let step = Int(environment["CAPTURE_STEP"] ?? "2") ?? 2
        self.step = step
        let defaults = UserDefaults(suiteName: "capture." + UUID().uuidString)!
        defaults.set(step, forKey: "onboarding.ios.step")
        _tour = StateObject(wrappedValue: MobileOnboarding(defaults: defaults))
    }

    var body: some Scene {
        WindowGroup {
            MobileOnboardingView(tour: tour, session: .shared)
                .task {
                    do { try await capture() }
                    catch { try? mark("failure", error.localizedDescription) }
                }
        }
    }

    private func mark(_ name: String, _ value: String) throws {
        try value.write(to: URL.documentsDirectory.appendingPathComponent(name),
                        atomically: true, encoding: .utf8)
    }

    @MainActor private func capture() async throws {
        let docs = URL.documentsDirectory
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var editor: UITextView?
        for _ in 0..<100 {
            editor = scene?.windows.compactMap { findField($0) }.first
            if editor != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let field = editor else { throw CocoaError(.coderValueNotFound) }
        field.becomeFirstResponder()
        if step == 6 || step == 7 {
            let transcript = try String(contentsOf: docs.appendingPathComponent("previous-transcript"), encoding: .utf8)
            field.selectAll(nil)
            field.insertText(transcript)
            try mark("field-ready", "ready")
            while !FileManager.default.fileExists(atPath: docs.appendingPathComponent("start").path) {
                try await Task.sleep(for: .milliseconds(100))
            }
            field.selectAll(nil)
            try mark("selected", field.selectedTextRange.flatMap { field.text(in: $0) } ?? "")
            return
        }
        guard step == 2 else { return }
        let directory = ParakeetRecognizer.shared.modelDirectory
        try mark("model-path", directory.path)
        while !FileManager.default.fileExists(atPath: docs.appendingPathComponent("start").path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        let clip = try AudioClip.load(url: docs.appendingPathComponent("input.wav"))
        let language = ProcessInfo.processInfo.environment["CAPTURE_LANG"] ?? "en"
        if language == "hi", #available(iOS 26, *) {
            try await AppleDictationEngine.download(language)
            let module = DictationTranscriber(locale: Locale(identifier: "hi-IN"), contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [])
            let formats = await module.availableCompatibleAudioFormats
            try mark("available-formats", formats.map(\.description).joined(separator: "\n"))
        }
        let result = try await ParakeetRecognizer.shared.transcribe(clip, language: language)
        field.insertText(result.text)
        try mark("recognized", result.text)
    }

    @MainActor private func findField(_ view: UIView) -> UITextView? {
        if let text = view as? UITextView, text.isEditable { return text }
        for child in view.subviews {
            if let field = findField(child) { return field }
        }
        return nil
    }
}
