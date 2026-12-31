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
    /// Swipes every fully typed word over ideal key centres with finger noise and rounded corners, and counts
    /// how often the engine puts the word first and among three. Cases: full words, `before` ends with the word.
    /// Проводить свайпом кожне слово центрами клавіш із шумом пальця та зрізаними кутами й рахує, як часто
    /// рушій ставить слово першим і серед трьох.
    static func glide(_ cases: [SimCase], engine: KeyboardCompletionLexicon, count: Int) async throws {
        struct Noise { var state: UInt64
            mutating func unit() -> Double { state = state &* 6364136223846793005 &+ 1442695040888963407; return Double(state >> 11) / 9007199254740992 }
            mutating func gauss() -> Double { (-2 * log(max(1e-12, unit()))).squareRoot() * cos(2 * .pi * unit()) } }
        for sigma in [0.0, 0.2, 0.3] {
            var noise = Noise(state: 7), first = 0, three = 0, total = 0, time = 0.0
            var missed: [String] = []
            for test in cases.prefix(count) {
                guard let layout = KeyboardLayout(rawValue: test.lang),
                      let word = KeyboardWord(before: test.before, after: "", selection: nil), word.text.count >= 2 else { continue }
                if total == 0 { await engine.prepare(layout) }
                var keys: [Character: KeyboardGlidePath.Point] = [:]
                let rows = layout.letters, width = Double(rows[0].count)
                for (y, row) in rows.enumerated() {
                    let slots = Double(row.count + (y == 2 ? 2 : 0)), pitch = width / slots
                    for (x, letter) in row.enumerated() { keys[letter] = .init(x: (Double(x) + 0.5 + (y == 2 ? 1 : 0)) * pitch, y: Double(y) + 0.5) }
                }
                let target = KeyboardWord.completionKey(word.text)
                guard target.allSatisfy({ keys[$0] != nil }) else { continue }
                var line: [KeyboardGlidePath.Point] = []
                for letter in target { let k = keys[letter]!; line.append(.init(x: k.x + noise.gauss() * sigma, y: k.y + noise.gauss() * sigma * 0.7)) }
                var path = KeyboardGlidePath.resampled(line, count: 60)
                for _ in 0..<2 { for i in path.indices.dropFirst().dropLast() {
                    path[i] = .init(x: (path[i - 1].x + path[i].x + path[i + 1].x) / 3, y: (path[i - 1].y + path[i].y + path[i + 1].y) / 3) } }
                guard let gesture = KeyboardGlidePath(points: path, keys: keys) else { continue }
                let clock = ContinuousClock.now
                let result = await engine.words(along: gesture, after: word.previous, clause: word.clauseWords, layout: layout).map(KeyboardWord.completionKey)
                let spent = clock.duration(to: .now).components
                time += Double(spent.seconds) * 1000 + Double(spent.attoseconds) / 1e15
                total += 1; first += result.first == target ? 1 : 0; three += result.prefix(3).contains(target) ? 1 : 0
                if result.first != target, missed.count < 12 { missed.append("\(target)>\(result.prefix(3).joined(separator: "/"))") }
            }
            print("sigma \(sigma): \(total) words, first \(100 * first / max(1, total))%, in three \(100 * three / max(1, total))%, \((time / Double(max(1, total)) * 10).rounded() / 10) ms", sigma == 0.2 ? missed.joined(separator: " ") : "")
        }
    }

    static func main() async throws {
        let input = CommandLine.arguments[1]
        let lines = try String(contentsOfFile: input, encoding: .utf8).split(whereSeparator: \.isNewline)
        let decoder = JSONDecoder()
        let cases = try lines.map { try decoder.decode(SimCase.self, from: Data($0.utf8)) }
        let engine = KeyboardCompletionLexicon()
        if let count = ProcessInfo.processInfo.environment["TACET_SIM_GLIDE"].flatMap(Int.init) {
            try await glide(cases, engine: engine, count: count)
            return
        }
        if let codes = ProcessInfo.processInfo.environment["TACET_SIM_COMPANIONS"] {
            await engine.setCompanions(codes.split(separator: ",").compactMap { KeyboardLayout(rawValue: String($0)) })
        }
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
