import Foundation

// Typing simulator: feeds field states (text before, text after, selection) to the real engine and
// prints what the suggestion strip would show. Empty synthetic storage; no personal data is read.
// Симулятор набору: подає рушію стани поля (текст до, після, виділення) і друкує вміст смуги підказок.
enum DictationBridge {
    static let settings = KeyboardDictionarySettings()
    static func keyboardDictionarySettings() throws -> KeyboardDictionarySettings { settings }
    static func keyboardLearning(_ layout: KeyboardLayout, generation: UUID) throws -> KeyboardLearnedVocabulary {
        .init(generation: generation)
    }
    static func setKeyboardLearning(_ value: KeyboardLearnedVocabulary, layout: KeyboardLayout) throws {}
}

struct SimCase: Decodable {
    let id: String
    let lang: String
    let before: String
    var after: String?
    var sel: String?
    /// The word is being written with the keys (as opposed to a caret put on an earlier word).
    var typing: Bool?
}

struct SimResult: Encodable {
    let id: String
    /// False when the keyboard shows no strip at all for this field state.
    let valid: Bool
    let word: String
    let known: Bool
    /// The strip as shown, including the typed text in the first slot when it is there.
    let choices: [String]
    /// The strip without the typed literal.
    let shown: [String]
}

@main struct Simulator {
    static func main() async throws {
        let input = CommandLine.arguments[1]
        let lines = try String(contentsOfFile: input, encoding: .utf8).split(whereSeparator: \.isNewline)
        let decoder = JSONDecoder()
        let cases = try lines.map { try decoder.decode(SimCase.self, from: Data($0.utf8)) }
        let engine = KeyboardCompletionLexicon()
        let encoder = JSONEncoder()
        var output = ""
        var prepared: KeyboardLayout?
        for test in cases {
            guard let layout = KeyboardLayout(rawValue: test.lang) else { fatalError("Unknown language \(test.lang)") }
            if prepared != layout { await engine.prepare(layout); prepared = layout }
            let result: SimResult
            if let word = KeyboardWord(before: test.before, after: test.after ?? "", selection: test.sel, typing: test.typing ?? false) {
                let match = await engine.match(for: word, layout: layout)
                guard match.indexed else { fatalError("Missing language pack \(test.lang)") }
                let choices = match.choices(for: word)
                let shown = !word.text.isEmpty && choices.first == word.text ? Array(choices.dropFirst()) : choices
                result = .init(id: test.id, valid: true, word: word.text, known: match.known, choices: choices, shown: shown)
            } else {
                result = .init(id: test.id, valid: false, word: "", known: false, choices: [], shown: [])
            }
            output += String(decoding: try encoder.encode(result), as: UTF8.self) + "\n"
        }
        FileHandle.standardOutput.write(Data(output.utf8))
    }
}
