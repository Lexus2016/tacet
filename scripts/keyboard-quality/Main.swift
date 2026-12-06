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
        let pinyin = KeyboardPinyinLexicon()
        let timingFile = ProcessInfo.processInfo.environment["TACET_KEYBOARD_TIMINGS"]
        let clock = ContinuousClock()
        var timings: [String: [Double]] = [:]
        var observed: [Observation] = []
        for layout in KeyboardLayout.allCases {
            let cases = tests.filter { $0.language == layout.rawValue }
            guard !cases.isEmpty else { continue }
            if layout.usesPinyin { await pinyin.prepare() } else { await engine.prepare(layout) }
            for pass in 0..<(timingFile == nil ? 1 : 21) {
                for test in cases {
                    let start = clock.now
                    let choices: [String]
                    let alternatives: [String]
                    let match: KeyboardCompletionLexicon.Match
                    var protected = false
                    if layout.usesPinyin {
                        var composition = KeyboardPinyinComposition()
                        for letter in test.before { composition.append(String(letter)) }
                        choices = await pinyin.candidates(for: composition.text)
                        alternatives = Array(choices.prefix(3))
                        match = .init(known: false, completions: [], corrections: [], indexed: !choices.isEmpty)
                    } else {
                        guard let word = KeyboardWord(before: test.before, after: test.after ?? "", selection: nil) else {
                            fatalError("Invalid fixture / Хибний приклад: \(test.id)")
                        }
                        match = await engine.match(for: word, layout: layout)
                        choices = match.choices(for: word)
                        // A bare prefix shows three completions without the quoted literal; count them all.
                        // Для голого початку панель показує три доповнення без набраного тексту — рахуємо всі.
                        alternatives = word.text.isEmpty || choices.first != word.text ? choices : Array(choices.dropFirst())
                        protected = match.known && match.corrections.isEmpty && choices.first == word.text
                    }
                    if pass > 0 {
                        let time = start.duration(to: clock.now).components
                        timings[layout.rawValue, default: []].append(Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15)
                        continue
                    }
                    let accepted = Set(test.accepted.map(KeyboardWord.completionKey))
                    let first = alternatives.first.map { accepted.contains(KeyboardWord.completionKey($0)) } ?? false
                    let visible = alternatives.contains { accepted.contains(KeyboardWord.completionKey($0)) }
                    observed.append(.init(test: test, choices: choices, completions: match.completions,
                                          corrections: match.corrections, known: match.known, indexed: match.indexed,
                                          first: test.kind == "protected" ? protected : first,
                                          visible: test.kind == "protected" ? protected : visible))
                }
            }
        }
        if let timingFile {
            try JSONEncoder().encode(timings).write(to: URL(fileURLWithPath: timingFile))
        }
        guard observed.count == tests.count, observed.allSatisfy(\.indexed) else {
            fatalError("Missing cases or bundled packs / Відсутні приклади чи словники")
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(observed), as: UTF8.self))
    }
}
