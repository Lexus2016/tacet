import Darwin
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
    /// Milliseconds from the field state to the choices, engine only.
    var ms: Double?
    var fix: String?
    var margin: Int?
    var cost: Double?
    var rank: Int?
}

func footprint() -> Double {
    var info = task_vm_info_data_t()
    var size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size) }
    }
    return (Double(info.phys_footprint) / 1_048_576 * 10).rounded() / 10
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
        let clock = ContinuousClock()
        let timed = ProcessInfo.processInfo.environment["TACET_SIM_TIMINGS"] != nil
        for (number, test) in cases.enumerated() {
            if timed, number % 10_000 == 0 { FileHandle.standardError.write(Data("after \(number) cases: \(footprint()) MB\n".utf8)) }
            let start = clock.now
            guard let layout = KeyboardLayout(rawValue: test.lang) else { fatalError("Unknown language \(test.lang)") }
            if prepared != layout {
                let before = footprint(), began = clock.now
                await engine.prepare(layout)
                prepared = layout
                if timed {
                    let time = began.duration(to: clock.now).components
                    let ms = Int(Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15)
                    FileHandle.standardError.write(Data("prepare \(layout.rawValue): \(ms) ms, \(before) -> \(footprint()) MB\n".utf8))
                }
            }
            var result: SimResult
            if let word = KeyboardWord(before: test.before, after: test.after ?? "", selection: test.sel, typing: test.typing ?? false) {
                let match = await engine.match(for: word, layout: layout)
                guard match.indexed else { fatalError("Missing language pack \(test.lang)") }
                let choices = match.choices(for: word)
                let shown = !word.text.isEmpty && choices.first == word.text ? Array(choices.dropFirst()) : choices
                result = .init(id: test.id, valid: true, word: word.text, known: match.known, choices: choices, shown: shown,
                               fix: match.confident?.word, margin: match.confident?.margin, cost: match.confident?.cost,
                               rank: match.confident?.rank)
            } else {
                result = .init(id: test.id, valid: false, word: "", known: false, choices: [], shown: [])
            }
            if timed {
                let time = start.duration(to: clock.now).components
                result.ms = Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15
            }
            output += String(decoding: try encoder.encode(result), as: UTF8.self) + "\n"
        }
        if timed { FileHandle.standardError.write(Data("after \(cases.count) cases: \(footprint()) MB\n".utf8)) }
        FileHandle.standardOutput.write(Data(output.utf8))
    }
}
