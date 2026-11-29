import Foundation

// Isolated empty storage: no user dictionary or Keychain is read.
// Ізольоване порожнє сховище: особистий словник і захищені дані не читаються.
enum DictationBridge {
    static let settings = KeyboardDictionarySettings()
    static func keyboardDictionarySettings() throws -> KeyboardDictionarySettings { settings }
    static func keyboardLearning(_ layout: KeyboardLayout, generation: UUID) throws -> KeyboardLearnedVocabulary {
        .init(generation: generation)
    }
    static func setKeyboardLearning(_ value: KeyboardLearnedVocabulary, layout: KeyboardLayout) throws {}
}

struct QualityCase: Codable {
    let id: String
    let language: String
    let kind: String
    let before: String
    var after: String?
    let accepted: [String]
}
struct CaseFile: Codable { let cases: [QualityCase] }
struct Observation: Codable {
    let test: QualityCase
    let choices: [String]
    let completions: [String]
    let corrections: [String]
    let known: Bool
    let indexed: Bool
    let first: Bool
    let visible: Bool
}

@main struct QualityRunner {
    static func main() async throws {
        let path = CommandLine.arguments[1]
        let tests = try JSONDecoder().decode(CaseFile.self, from: Data(contentsOf: URL(fileURLWithPath: path))).cases
        let engine = KeyboardCompletionLexicon()
        var observed: [Observation] = []
        for layout in KeyboardLayout.allCases where !layout.usesPinyin {
            await engine.prepare(layout)
            for test in tests where test.language == layout.rawValue {
                guard let word = KeyboardWord(before: test.before, after: test.after ?? "", selection: nil) else {
                    fatalError("Invalid fixture / Хибний приклад: \(test.id)")
                }
                let match = await engine.match(for: word, layout: layout)
                let choices = match.choices(for: word)
                let alternatives = word.text.isEmpty ? choices : Array(choices.dropFirst())
                let accepted = Set(test.accepted.map(KeyboardWord.completionKey))
                let first = alternatives.first.map { accepted.contains(KeyboardWord.completionKey($0)) } ?? false
                let visible = alternatives.contains { accepted.contains(KeyboardWord.completionKey($0)) }
                let protected = match.known && match.corrections.isEmpty && choices.first == word.text
                observed.append(.init(test: test, choices: choices, completions: match.completions,
                                      corrections: match.corrections, known: match.known, indexed: match.indexed,
                                      first: test.kind == "protected" ? protected : first,
                                      visible: test.kind == "protected" ? protected : visible))
            }
        }
        guard observed.count == tests.count, observed.allSatisfy(\.indexed) else {
            fatalError("Missing cases or bundled packs / Відсутні приклади чи словники")
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(observed), as: UTF8.self))
    }
}
