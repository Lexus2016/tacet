import Foundation

/// «Fix the text» on the Mac: corrects without translating. The iPhone has its own rule in WholeTextFix, where
/// the keyboard also sets the language.
/// «Виправити текст» на Mac: виправляє без перекладу. На iPhone власне правило у WholeTextFix, де клавіатура
/// ще й визначає мову.
enum TextFix {
    static let instruction = """
    Fix the spelling, typos, grammar and punctuation of the selected text and tidy its formatting: capital \
    letters, spaces, line breaks and lists. \(SpeechFillers.rule) Otherwise keep the language, the meaning, the \
    wording and the tone. Do not summarise, expand or answer it. Do not translate it.
    """

    /// A correction is about as long as the text, less the fillers. A much shorter answer has lost a part of it.
    /// Виправлений текст приблизно такий самий завдовжки, без слів-паразитів. Набагато коротша відповідь щось загубила.
    static func isPlausible(_ answer: String, for original: String) -> Bool {
        guard original.count > 60 else { return true }
        let ratio = Double(answer.count) / Double(original.count)
        return ratio > 0.5 && ratio < 1.5
    }

    /// Pictures and files inside the text would be lost by replacing it. / Картинки й файли в тексті зникли б після заміни.
    static func hasAttachments(_ text: String) -> Bool { text.unicodeScalars.contains("\u{FFFC}") }

    static func isIncluded(in plan: String) -> Bool { plan != "free" && plan != "paused" }
}
