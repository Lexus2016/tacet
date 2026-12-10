import Foundation
import CoreGraphics

enum KeyboardCapitalization {
    case none, sentences, words, allCharacters

    func startsUppercase(after preceding: String) -> Bool {
        switch self {
        case .none: return false
        case .allCharacters: return true
        case .words: return preceding.last?.isWhitespace != false
        case .sentences:
            let reversed = preceding.reversed().drop(while: { "\"“‘«([{".contains($0) })
            let whitespace = reversed.prefix(while: \.isWhitespace)
            if whitespace.contains(where: \.isNewline) { return true }
            let content = reversed.dropFirst(whitespace.count)
            guard let last = content.first else { return true }
            guard !whitespace.isEmpty else { return false }
            let terminal = content.drop(while: { "”’»\")]}".contains($0) }).first ?? last
            return ".!?…".contains(terminal)
        }
    }
}

/// A quick second space ends a sentence only in the unchanged field after a word.
/// Швидкий другий пробіл завершує речення лише в незміненому полі після слова.
struct KeyboardSpaceShortcut {
    private var expectedBefore: String?
    private var expectedAfter: String?
    private var document: UUID?
    private var lastSpace: TimeInterval?

    mutating func reset() { self = Self() }

    mutating func replacesSpace(before: String?, after: String?, selection: String?,
                               document: UUID?, now: TimeInterval) -> Bool {
        let replace = selection?.isEmpty != false && expectedBefore != nil
            && before.map { String($0.suffix(64)) } == expectedBefore
            && after.map { String($0.prefix(32)) } == expectedAfter
            && document == self.document
            && lastSpace.map { now >= $0 && now - $0 <= 0.8 } == true
        reset()
        if replace { return true }
        guard selection?.isEmpty != false, let before, let last = before.last,
              last.isLetter || last.isNumber || "\"'”’»)]}".contains(last) else { return false }
        expectedBefore = String((before.suffix(63) + " ").suffix(64))
        expectedAfter = after.map { String($0.prefix(32)) }
        self.document = document
        lastSpace = now
        return false
    }
}

struct KeyboardPinyinComposition {
    static let maximumLength = 32
    private(set) var text = ""

    static func letter(_ input: String) -> String? {
        let bytes = input.utf8
        guard bytes.count == 1, let value = bytes.first,
              (65...90).contains(value) || (97...122).contains(value) else { return nil }
        return input.lowercased()
    }

    mutating func append(_ letter: String) {
        guard text.count < Self.maximumLength, let letter = Self.letter(letter) else { return }
        text += letter
    }

    mutating func deleteBackward() {
        if !text.isEmpty { text.removeLast() }
    }
}

struct KeyboardPinyinDictionary: Sendable {
    static let maximumCandidates = 16
    private let table: [String: [String]]

    init(contents: String) {
        var table: [String: [String]] = [:]
        for line in contents.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "\t", maxSplits: 1)
            guard pair.count == 2, pair[0].utf8.allSatisfy({ (97...122).contains($0) }),
                  pair[0].utf8.count <= KeyboardPinyinComposition.maximumLength else { continue }
            let syllables = String(pair[0])
            let candidate = String(pair[1])
            if table[syllables, default: []].count < Self.maximumCandidates,
               !table[syllables, default: []].contains(candidate) {
                table[syllables, default: []].append(candidate)
            }
        }
        self.table = table
    }

    func candidates(for pinyin: String) -> [String] { table[pinyin] ?? [] }
}

/// How many suggestions the strip shows. Three slots are narrow, so a long word would shrink to fit;
/// when any of the three would not fit at full size, only the two best are kept, in wider slots.
/// The literal stays first and the lowest-ranked option is the one dropped (owner, 2026-12-10).
/// Скільки підказок показує смуга. Три місця вузькі, і довге слово зменшувалося б; якщо якесь із трьох
/// не вміщується в повний розмір, лишаються дві найкращі в ширших місцях. Літерал лишається першим,
/// відкидається найнижча за рейтингом підказка (власник, 10.12.2026).
enum KeyboardStripFit {
    /// `slotWidth` is the text room of one of three slots; `width` measures what a slot would show.
    /// Without a known width every choice is kept.
    static func choices(_ choices: [String], slotWidth: CGFloat,
                        width: (_ index: Int, _ title: String) -> CGFloat) -> [String] {
        guard choices.count == 3, slotWidth > 0 else { return choices }
        let fits = choices.enumerated().allSatisfy { width($0.offset, $0.element) <= slotWidth }
        return fits ? choices : Array(choices.prefix(2))
    }
}

struct KeyboardWord: Equatable, Sendable {
    let text: String
    let addsSpace: Bool
    let selected: Bool
    let trailing: String
    let previous: String?
    let contextWords: [String]
    /// Up to ten preceding words back to the nearest punctuation: the clause a subject can come from.
    /// До десяти попередніх слів до найближчого розділового знака — речення, з якого береться підмет.
    let clauseWords: [String]
    static let clauseLength = 10

    init?(before: String?, after: String?, selection: String?) {
        if let selection, !selection.isEmpty {
            guard selection.prefix(49).count < 49, selection.first?.isLetter == true,
                  selection.last?.isLetter == true, selection.allSatisfy(Self.isWordCharacter),
                  before?.last.map(Self.isWordCharacter) != true, after?.first.map(Self.isWordCharacter) != true
            else { return nil }
            text = selection
            selected = true
            trailing = ""
            addsSpace = false
            previous = Self.precedingWord(in: before ?? "")
            contextWords = Self.precedingWords(in: before ?? "")
            clauseWords = Self.precedingWords(in: before ?? "", count: Self.clauseLength)
            return
        }
        let reversed = (before ?? "").reversed().prefix(49).prefix(while: Self.isWordCharacter)
        let right = (after ?? "").prefix(49).prefix(while: Self.isWordCharacter)
        guard reversed.count + right.count < 49 else { return nil }
        let left = String(reversed.reversed().drop(while: { !$0.isLetter }))
        let trailing = String(right.reversed().drop(while: { !$0.isLetter }).reversed())
        let word = left + trailing
        // The predictor reads at most 160 preceding characters, even in a long host document.
        // Навіть у довгому документі застосунку для підказок потрібно до 160 попередніх символів.
        let preceding = String((before ?? "").suffix(160 + reversed.count).dropLast(reversed.count))
        previous = Self.precedingWord(in: preceding)
        contextWords = Self.precedingWords(in: preceding)
        clauseWords = Self.precedingWords(in: preceding, count: Self.clauseLength)
        if word.isEmpty {
            guard before?.last?.isWhitespace == true, previous != nil,
                  after?.first.map(Self.isWordCharacter) != true else { return nil }
        } else {
            // A single joiner can begin the rest of a word (зв’ → зв’язок, кто- → кто-то).
            // Один апостроф чи дефіс після літери може продовжувати слово.
            let endsInJoiner = trailing.isEmpty && word.last.map(Self.isJoiner) == true
                && word.dropLast().last?.isLetter == true
            guard word.first?.isLetter == true, word.last?.isLetter == true || endsInJoiner else { return nil }
        }
        text = word
        self.trailing = trailing
        selected = false
        addsSpace = trailing.isEmpty && after?.isEmpty != false
    }

    private static func isJoiner(_ character: Character) -> Bool {
        character == "'" || character == "’" || character == "-" || character == "ʼ"
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || isJoiner(character)
    }

    var endsInJoiner: Bool { text.last.map(Self.isJoiner) == true }

    var canComplete: Bool {
        !selected && trailing.isEmpty
    }

    var completionPrefix: String {
        Self.completionKey(text)
    }

    static func completionKey(_ text: String) -> String {
        text.lowercased().precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "ʼ", with: "'")
    }

    static func precedingWord(in text: String) -> String? {
        let end = text.suffix(160).reversed().drop(while: { $0 == " " || $0 == "\t" })
        guard let last = end.first, last.isLetter || last == "'" || last == "’" || last == "ʼ" else { return nil }
        let word = String(end.prefix(48).prefix(while: Self.isWordCharacter).reversed())
        return word.isEmpty ? nil : completionKey(word)
    }

    // Ephemeral two-word context stops at punctuation/newlines; only the last word is learned.
    // Тимчасовий контекст двох слів зупиняється на пунктуації/новому рядку; навчання зберігає лише останнє слово.
    static func precedingWords(in text: String, count: Int = 2) -> [String] {
        var remaining = text.suffix(160)
        var words: [String] = []
        for _ in 0..<count {
            while remaining.last == " " || remaining.last == "\t" { remaining.removeLast() }
            guard remaining.last?.isLetter == true else { break }
            let reversed = remaining.reversed().prefix(49).prefix(while: isWordCharacter)
            guard !reversed.isEmpty, reversed.count < 49 else { break }
            let word = String(reversed.reversed())
            guard word.first?.isLetter == true else { break }
            words.append(completionKey(word))
            remaining = remaining.dropLast(word.count)
        }
        return Array(words.reversed())
    }

    func matchingCase(_ candidate: String) -> String {
        if text.count > 1, text.allSatisfy({ !$0.isLowercase }) { return candidate.uppercased() }
        if text.first?.isUppercase == true { return candidate.prefix(1).uppercased() + candidate.dropFirst() }
        return candidate
    }

    // Like the system keyboard, complete the word around the caret wherever the caret sits.
    // Як системна клавіатура, доповнюємо слово біля курсора, де б курсор не стояв.
    func completions(_ candidates: [String]) -> [String] {
        let prefix = completionPrefix
        let length = prefix.unicodeScalars.count
        let matches = candidates.lazy.compactMap { candidate -> String? in
            let normalized = Self.completionKey(candidate)
            // The first vowel sign can extend the last typed character (म → में).
            // Знак голосного може доповнити останній введений символ (म → में).
            guard normalized.unicodeScalars.starts(with: prefix.unicodeScalars),
                  normalized.unicodeScalars.count > length,
                  normalized.allSatisfy(Self.isWordCharacter) else { return nil }
            let suffix = normalized.hasPrefix(prefix)
                ? String(candidate.dropFirst(prefix.count))
                : String(normalized.unicodeScalars.dropFirst(length))
            return matchingCase(text + suffix)
        }
        return options(matches)
    }

    func options<Candidates: Sequence>(_ candidates: Candidates) -> [String] where Candidates.Element == String {
        var seen = Set<String>()
        var result: [String] = []
        for candidate in candidates {
            let word = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty, word != text, seen.insert(Self.completionKey(word)).inserted else { continue }
            result.append(word)
            if result.count == 3 { break }
        }
        return result
    }

    /// Most single-letter edits a suggested fix may be away from a typed word of `length` letters: two from
    /// five letters on, one for shorter words. A swapped neighbouring pair counts as one edit. A word with
    /// two mistakes must be corrected (owner, 2026-12-10).
    /// Найбільше правок в одну літеру між набраним словом із `length` літер і виправленням: дві від п'яти
    /// літер, одна для коротших. Перестановка сусідніх літер — одна правка. Слово з двома помилками
    /// має виправлятися (власник, 10.12.2026).
    static func correctionTolerance(typedLength length: Int) -> Int { length >= 4 ? 2 : 1 }

    func corrections(_ candidates: [String]) -> [String] {
        let original = Array(text.lowercased())
        guard original.count >= 3 else { return [] }
        let limit = Self.correctionTolerance(typedLength: original.count)
        let nearby = candidates.prefix(12).filter { candidate in
            let letters = Array(candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            return !letters.isEmpty && letters.allSatisfy(Self.isWordCharacter)
                && Self.isNearby(original, letters, limit: limit)
        }
        return options(Array(nearby))
    }

    func correctionDistance(to candidate: String) -> Int? {
        let original = Array(completionPrefix)
        guard original.count >= 3 else { return nil }
        return Self.distance(original, Array(Self.completionKey(candidate)), limit: Self.correctionTolerance(typedLength: original.count))
    }

    /// Vocabulary words one typo away from the typed word (two for words of five letters or more):
    /// closest first, vocabulary order within the same distance, in the typed word's letter case.
    /// Слова словника на відстані однієї одруківки від набраного (двох — для слів від п'яти літер):
    /// спершу найближчі, за однакової відстані — у порядку словника, у регістрі набраного слова.
    func nearby(in vocabulary: [[Character]]) -> [String] {
        let original = Array(completionPrefix)
        guard original.count >= 3 else { return [] }
        let limit = Self.correctionTolerance(typedLength: original.count)
        var ranked: [(distance: Int, rank: Int, letters: [Character])] = []
        for (rank, candidate) in vocabulary.enumerated() {
            guard let distance = Self.distance(original, candidate, limit: limit), distance > 0 else { continue }
            ranked.append((distance, rank, candidate))
        }
        ranked.sort { ($0.distance, $0.rank) < ($1.distance, $1.rank) }
        let uppercase = text.count > 1 && text.allSatisfy { !$0.isLowercase }
        let capitalized = text.first?.isUppercase == true
        return options(ranked.prefix(6).map { entry in
            let word = String(entry.letters)
            if uppercase { return word.uppercased() }
            return capitalized ? word.prefix(1).uppercased() + word.dropFirst() : word
        })
    }

    private static func isNearby(_ original: [Character], _ candidate: [Character], limit: Int) -> Bool {
        distance(original, candidate, limit: limit) != nil
    }

    private static func distance(_ original: [Character], _ candidate: [Character], limit: Int) -> Int? {
        guard abs(original.count - candidate.count) <= limit else { return nil }
        if original.count == candidate.count {
            let mismatches = original.indices.filter { original[$0] != candidate[$0] }
            if mismatches.count == 2, mismatches[1] == mismatches[0] + 1,
               original[mismatches[0]] == candidate[mismatches[1]],
               original[mismatches[1]] == candidate[mismatches[0]] {
                return 1
            }
        }
        var previous = Array(0...candidate.count)
        for (index, letter) in original.enumerated() {
            var current = [index + 1]
            for (column, replacement) in candidate.enumerated() {
                current.append(min(current[column] + 1, previous[column + 1] + 1,
                                   previous[column] + (letter == replacement ? 0 : 1)))
            }
            previous = current
        }
        return previous[candidate.count] <= limit ? previous[candidate.count] : nil
    }

    func replacement(_ choice: String) -> String {
        choice + (addsSpace ? " " : "")
    }

    static func dictionary(for layout: KeyboardLayout, in languages: [String]) -> String? {
        let locale = layout.speechLocale.lowercased()
        let normalize: (String) -> String = { $0.lowercased().replacingOccurrences(of: "_", with: "-") }
        return languages.first { normalize($0) == locale }
            ?? languages.first { normalize($0).prefix(while: { $0 != "-" }) == layout.rawValue }
    }
}

enum KeyboardDeletion {
    enum Unit {
        case character, word, sentence, paragraph
    }

    /// Hold time before the first repeat; the first character is deleted on touch-down.
    /// Час утримання до першого повтору; перший символ видаляється одразу при дотику.
    static let holdSeconds: TimeInterval = 0.32

    static func unit(after held: Duration) -> Unit {
        if held >= .milliseconds(3_800) { return .paragraph }
        if held >= .milliseconds(2_500) { return .sentence }
        if held >= .milliseconds(1_200) { return .word }
        return .character
    }

    static func interval(for unit: Unit) -> Duration {
        switch unit {
        case .character: .milliseconds(55)
        case .word: .milliseconds(110)
        case .sentence: .milliseconds(170)
        case .paragraph: .milliseconds(230)
        }
    }

    static func count(in before: String, unit: Unit) -> Int {
        if unit == .character { return before.isEmpty ? 0 : 1 }
        let tail = before.reversed().prefix(64)
        let isBoundary: (Character) -> Bool
        switch unit {
        case .character: return before.isEmpty ? 0 : 1
        case .word: isBoundary = { $0.isWhitespace || $0.isPunctuation }
        case .sentence: isBoundary = { $0.isNewline || ".!?…".contains($0) }
        case .paragraph: isBoundary = { $0.isNewline }
        }
        let leading = tail.prefix { $0.isWhitespace || isBoundary($0) }
        let body = tail.dropFirst(leading.count).prefix { !isBoundary($0) }
        return leading.count + body.count
    }
}

enum KeyboardCursor {
    static func horizontalOffset(before: String?, after: String?, steps: Int) -> Int {
        if steps < 0 { return -(before ?? "").suffix(-steps).utf16.count }
        return (after ?? "").prefix(steps).utf16.count
    }

    static func verticalOffset(before: String, after: String, down: Bool) -> Int {
        let column = self.column(before: before)
        if down, let lineBreak = after.firstIndex(where: \.isNewline) {
            let nextStart = after.index(after: lineBreak)
            let nextLine = after[nextStart...].prefix { !$0.isNewline }
            return after[..<nextStart].utf16.count + nextLine.prefix(column).utf16.count
        }
        if !down, let lineBreak = before.lastIndex(where: \.isNewline) {
            let previousLine = before[..<lineBreak].suffix(from: startOfLine(in: before[..<lineBreak]))
            return -(before[lineBreak...].utf16.count + previousLine.dropFirst(column).utf16.count)
        }
        return 0
    }

    static func column(before: String) -> Int {
        before[startOfLine(in: before[...])...].count
    }

    static func offset(toColumn column: Int, before: String, after: String) -> Int {
        let left = before[startOfLine(in: before[...])...]
        let steps = column - left.count
        let right = after.prefix { !$0.isNewline }
        if steps < 0 { return -left.suffix(-steps).utf16.count }
        return right.prefix(steps).utf16.count
    }

    private static func startOfLine(in text: Substring) -> String.Index {
        guard let lineBreak = text.lastIndex(where: \.isNewline) else { return text.startIndex }
        return text.index(after: lineBreak)
    }
}

/// A small layout-based tie-breaker, not a measured touch model or an autocorrect rule.
/// Невелика поправка за розкладкою, а не виміряна модель дотику чи правило автоматичної заміни.
struct KeyboardTypoModel: Sendable {
    private let neighbors: [Character: Set<Character>]

    init(layout: KeyboardLayout) {
        guard layout != .hindi, !layout.usesPinyin else { neighbors = [:]; return }
        let rows = layout.letters.map(Array.init)
        let width = rows.map(\.count).max() ?? 0
        var points: [Character: (x: Double, y: Double)] = [:]
        for (row, letters) in rows.enumerated() {
            let offset = Double(width - letters.count) / 2
            for (column, letter) in letters.enumerated() {
                points[letter] = (Double(column) + offset, Double(row))
            }
        }
        neighbors = points.mapValues { point in
            Set(points.compactMap { letter, other in
                let dx = point.x - other.x, dy = point.y - other.y
                return dx * dx + dy * dy <= 1.7 ? letter : nil
            })
        }
    }

    func bonus(for typed: String, candidate: String) -> Int {
        let original = Array(typed), corrected = Array(candidate)
        guard original.count == corrected.count else { return 0 }
        var mismatch: Int?
        for index in original.indices where original[index] != corrected[index] {
            guard mismatch == nil else { return 0 }
            mismatch = index
        }
        guard let index = mismatch, neighbors[original[index]]?.contains(corrected[index]) == true else { return 0 }
        return 500
    }
}

enum KeyboardPreview {
    static func frame(above key: CGRect, inside bounds: CGRect) -> CGRect {
        let width = min(max(52, key.width + 24), max(0, bounds.width - 6))
        let height = min(68, max(58, key.height + 22), max(0, bounds.height - 2))
        let left = min(max(key.midX - width / 2, bounds.minX + 3), bounds.maxX - width - 3)
        let top = min(max(bounds.minY + 1, key.minY - height - 3), bounds.maxY - height - 1)
        return CGRect(x: left, y: top, width: width, height: height)
    }
}
