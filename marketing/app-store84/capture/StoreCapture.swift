import UIKit
import SwiftUI

/// Neutral capture canvas hosting the real keyboard extension; it is not a Tacet app screen.
/// Нейтральне поле для справжньої клавіатури; це не екран застосунку Tacet.
@main
struct CaptureApp: App {
    var body: some Scene {
        WindowGroup { CaptureHost().ignoresSafeArea(.keyboard) }
    }
}
struct CaptureHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CaptureEditor { CaptureEditor() }
    func updateUIViewController(_ controller: CaptureEditor, context: Context) {}
}

final class CaptureField: UITextView {
    var preferredLanguage = "en"
    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.last { $0.primaryLanguage?.hasPrefix(preferredLanguage) == true }
            ?? super.textInputMode
    }
}

final class CaptureEditor: UIViewController {
    private let field = CaptureField()
    private var mode: String { argument("--mode") ?? "typing" }
    private func argument(_ name: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), args.indices.contains(i + 1) else { return nil }
        return args[i + 1]
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        field.preferredLanguage = argument("--language") ?? "en"
        field.font = .systemFont(ofSize: 24, weight: .regular)
        field.backgroundColor = .systemBackground
        field.textColor = .label
        field.textContainerInset = UIEdgeInsets(top: 36, left: 24, bottom: 24, right: 24)
        field.autocapitalizationType = .sentences
        field.autocorrectionType = .yes
        field.spellCheckingType = .yes
        field.accessibilityIdentifier = "store-capture-text"
        field.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(field)
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            field.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            field.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
        field.text = argument("--text") ?? ""
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
        let text = field.text ?? ""
        if let target = argument("--select"), let range = text.range(of: target) {
            field.selectedRange = NSRange(range, in: text)
        } else if let caret = argument("--caret"), let position = Int(caret) {
            field.selectedRange = NSRange(location: min(position, text.utf16.count), length: 0)
        }
        let state: [String: Any] = ["host": "neutral UITextView capture canvas", "mode": mode,
                                  "preferred_language": field.preferredLanguage,
                                  "available_input_languages": UITextInputMode.activeInputModes.compactMap(\.primaryLanguage)]
        if let data = try? JSONSerialization.data(withJSONObject: state, options: .prettyPrinted) {
            try? data.write(to: URL.documentsDirectory.appendingPathComponent("capture-state.json"))
        }
    }
}
