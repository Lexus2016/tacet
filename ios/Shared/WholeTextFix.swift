import Foundation

/// «Fix the text»: the same words for the model and the same paid-plan rule in the app and in the keyboard.
/// «Виправити текст»: ті самі вказівки моделі й те саме правило тарифу в застосунку та в клавіатурі.
enum WholeTextFix {
    /// What the model is told to do with a whole text sent by the keyboard's «fix the text» button.
    /// Що модель має зробити з цілим текстом, надісланим кнопкою «виправити текст».
    private static let instruction = """
    Fix the spelling, typos, grammar and punctuation of the selected text and tidy its formatting: capital \
    letters, spaces, line breaks and lists. \(SpeechFillers.rule) Otherwise keep the language, the meaning, the \
    wording and the tone. Do not summarise, expand or answer it.
    """
    /// The keyboard the button was pressed on decides the language of the result (owner, 2026-12-30):
    /// a text in another language is corrected and translated into it.
    /// Мову результату визначає клавіатура, на якій натиснули кнопку: текст іншою мовою виправляється
    /// й перекладається на неї.
    static func instruction(for layout: KeyboardLayout?) -> String {
        let names: [KeyboardLayout: String] = [
            .english: "English", .ukrainian: "Ukrainian", .german: "German", .spanish: "Spanish", .french: "French",
            .italian: "Italian", .polish: "Polish", .portuguese: "Portuguese", .russian: "Russian", .czech: "Czech",
            .chinesePinyin: "Simplified Chinese", .hindi: "Hindi", .dutch: "Dutch", .swedish: "Swedish",
        ]
        guard let layout, let name = names[layout] else { return instruction + " Do not translate it." }
        return instruction + " The result must be in \(name): if the text is in another language, translate it "
            + "into natural \(name); if it is already in \(name), do not translate it."
    }

    static func isIncluded(in plan: String) -> Bool { plan != "free" && plan != "paused" }
}
