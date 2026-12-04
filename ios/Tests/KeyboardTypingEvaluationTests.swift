import Darwin
import XCTest
@testable import Tacet

/// Offline evaluation of the real suggestion engine on held-out sentences: completion keystroke
/// savings, next-word prediction, one-typo recovery, merged words and revisited word forms.
/// Runs only when TACET_EVAL_DIR points at held-out text (TEST_RUNNER_TACET_EVAL_DIR for xcodebuild).
/// Офлайн-оцінка справжнього рушія підказок на відкладених реченнях. Запускається лише з TACET_EVAL_DIR.
final class KeyboardTypingEvaluationTests: XCTestCase {
    private struct Random {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(max(1, bound)))
        }
    }

    private struct Tally: Codable { var hits = 0; var total = 0; var first = 0 }

    func testEvaluateTypingScenarios() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["TACET_EVAL_DIR"] else { throw XCTSkip("TACET_EVAL_DIR not set") }
        let codes = (environment["TACET_EVAL_LANGS"] ?? "uk,ru,en").split(separator: ",").map(String.init)
        let limit = Int(environment["TACET_EVAL_WORDS"] ?? "") ?? 500
        var report: [String: [String: Tally]] = [:]
        var failures: [String: [String: [String]]] = [:]
        let engine = KeyboardCompletionLexicon()
        for code in codes {
            guard let layout = KeyboardLayout(rawValue: code) else { continue }
            await engine.prepare(layout)
            var info = task_vm_info_data_t()
            var size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            _ = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size) }
            }
            print("EVAL \(code) memory_mb: \(info.phys_footprint / 1_048_576)")
            let morphology = KeyboardMorphology.bundled(for: layout)
            let index = KeyboardLexiconIndex.bundledURL(for: layout).flatMap { try? KeyboardLexiconIndex(url: $0) }
            func inLexicon(_ word: String) -> Bool { index?.candidate(for: word).map { $0.word == word } ?? false }
            let text = try String(contentsOfFile: "\(directory)/\(code).txt", encoding: .utf8)
            let sentences = text.split(whereSeparator: \.isNewline).map(String.init).filter { $0.count > 20 }
            let rows = layout.letters.map(Array.init)
            let width = rows.map(\.count).max() ?? 0
            var points: [Character: (Double, Double)] = [:]
            for (row, letters) in rows.enumerated() {
                for (column, letter) in letters.enumerated() {
                    points[letter] = (Double(column) + Double(width - letters.count) / 2, Double(row))
                }
            }
            let neighbors = points.mapValues { point in
                points.compactMap { letter, other in
                    let dx = point.0 - other.0, dy = point.1 - other.1
                    return dx * dx + dy * dy <= 1.7 && letter != Character(" ") && (dx != 0 || dy != 0) ? letter : nil
                }.sorted()
            }
            var random = Random(state: 20261204)
            var tallies: [String: Tally] = [:]
            var misses: [String: [String]] = [:]
            func note(_ name: String, _ hit: Bool, first: Bool = false, _ detail: @autoclosure () -> String) {
                tallies[name, default: Tally()].total += 1
                if hit { tallies[name, default: Tally()].hits += 1 }
                if first { tallies[name, default: Tally()].first += 1 }
                if !hit, misses[name, default: []].count < 60 { misses[name, default: []].append(detail()) }
            }
            func visible(_ before: String, _ after: String) async -> [String] {
                guard let word = KeyboardWord(before: before, after: after, selection: nil) else { return [] }
                let match = await engine.match(for: word, layout: layout)
                // Everything the bar shows except the typed text quoted in the first slot.
                // Усе, що показує панель, крім набраного тексту в лапках на першому місці.
                let choices = match.choices(for: word)
                let shown = !word.text.isEmpty && choices.first == word.text ? Array(choices.dropFirst()) : choices
                return Array(shown.prefix(3)).map { KeyboardWord.completionKey($0) }
            }
            var typedKeys = 0, fullKeys = 0, evaluated = 0
            sentenceLoop: for sentence in sentences {
                let tokens = sentence.split(separator: " ").map(String.init)
                var context = ""
                for (index, raw) in tokens.enumerated() {
                    defer { context += (context.isEmpty ? "" : " ") + raw }
                    let token = raw.trimmingCharacters(in: .punctuationCharacters)
                    guard token == raw, token.count >= 2, token.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }),
                          !context.isEmpty, context.last?.isLetter == true else { continue }
                    let target = KeyboardWord.completionKey(token)
                    let before = context + " "
                    evaluated += 1
                    if evaluated > limit { break sentenceLoop }
                    // 1. Next-word prediction before the first letter.
                    let predicted = await visible(before, "")
                    note("prediction_top2", predicted.prefix(2).contains(target), "\(context.suffix(30))|→\(target) got \(predicted)")
                    note("prediction_bar", predicted.contains(target), first: predicted.first == target, "\(target)")
                    // 2. Completion: letters needed until the word is on the bar.
                    let letters = Array(token)
                    var cost = letters.count + 1
                    if predicted.prefix(2).contains(target) { cost = 1 } else {
                        for count in 1..<letters.count {
                            if await visible(before + String(letters.prefix(count)), "").contains(target) {
                                cost = count + 1; break
                            }
                        }
                    }
                    typedKeys += cost; fullKeys += letters.count + 1
                    note("completion_by_half", cost <= (letters.count + 1) / 2 + 1, "\(target) cost \(cost)")
                    // 2b. The word on the bar after 1, 2 and 3 typed letters (words longer than that).
                    // Слово на панелі після 1, 2 і 3 набраних літер (для довших слів).
                    for count in 1...3 where letters.count > count {
                        let shown = await visible(before + String(letters.prefix(count)), "")
                        note("after_\(count)_letters", shown.contains(target), first: shown.first == target,
                             "\(String(letters.prefix(count)))→\(target) got \(shown)")
                    }
                    // 3. One realistic typo in a known word of 4+ letters (never in the first letter).
                    if letters.count >= 4 {
                        var typo = letters.map { Character($0.lowercased()) }
                        let at = 1 + random.next(typo.count - 1)
                        let kind = random.next(10)
                        let near = neighbors[typo[at]] ?? []
                        switch kind {
                        case 0...3 where !near.isEmpty: typo[at] = near[random.next(near.count)]
                        case 4...5: typo.remove(at: at)
                        case 6...7 where at < typo.count - 1: typo.swapAt(at, at + 1)
                        case 8 where !near.isEmpty: typo.insert(near[random.next(near.count)], at: at)
                        default: typo.insert(typo[at], at: at)
                        }
                        let typed = String(typo)
                        if typed != target {
                            let shown = await visible(before + typed, "")
                            note("typo_recovered", shown.contains(target), first: shown.first == target,
                                 "\(context.suffix(24))|\(typed)→\(target) got \(shown)")
                            if inLexicon(target) {
                                note("typo_known_target", shown.contains(target), first: shown.first == target,
                                     "\(context.suffix(24))|\(typed)→\(target) got \(shown)")
                            }
                            note("typo_split_harm", shown.first?.contains(" ") == true, "")
                        }
                    }
                    // 4. Missing space before the next word.
                    if index + 1 < tokens.count {
                        let next = tokens[index + 1]
                        if next.count >= 2, next.allSatisfy(\.isLetter), letters.count >= 2 {
                            let shown = await visible(before + token + next, "")
                            let expected = KeyboardWord.completionKey(token + " " + next)
                            note("merged_split", shown.contains(expected), first: shown.first == expected,
                                 "\(token)\(next) got \(shown)")
                            if inLexicon(KeyboardWord.completionKey(token)), inLexicon(KeyboardWord.completionKey(next)) {
                                note("merged_known_halves", shown.contains(expected), first: shown.first == expected,
                                     "\(token)\(next) got \(shown)")
                            }
                        }
                    }
                    // 5. Wrong form of the same word, revisited with the caret inside the sentence.
                    if let morphology, let previous = KeyboardWord.precedingWord(in: before),
                       morphology.constraint(after: previous) != nil {
                        let lemmas = Set(morphology.analyse(target).compactMap(\.lemma))
                        let siblings = Array(Set(lemmas.flatMap { morphology.forms(of: $0).map(\.form) })
                            .filter { $0 != target && $0.count >= 3 }).sorted()
                        let present = siblings.filter(inLexicon)
                        if !present.isEmpty {
                            let wrong = present[random.next(present.count)]
                            let rest = tokens.count > index + 1 ? " " + tokens[(index + 1)...].joined(separator: " ") : " "
                            let shown = await visible(before + wrong, rest)
                            note("revisit_form", shown.contains(target), first: shown.first == target,
                                 "\(previous) \(wrong)→\(target) got \(shown)")
                        }
                    }
                }
            }
            tallies["keystroke_savings_permille"] = Tally(hits: fullKeys == 0 ? 0 : 1000 * (fullKeys - typedKeys) / fullKeys,
                                                          total: 1000, first: 0)
            report[code] = tallies
            failures[code] = misses
            for (name, tally) in tallies.sorted(by: { $0.key < $1.key }) {
                print("EVAL \(code) \(name): \(tally.hits)/\(tally.total) first=\(tally.first)")
            }
        }
        await engine.release()
        if let output = environment["TACET_EVAL_OUT"] {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(report).write(to: URL(fileURLWithPath: "\(output)/report.json"))
            try JSONSerialization.data(withJSONObject: failures, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: "\(output)/failures.json"))
        }
    }
}
