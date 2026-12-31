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
    /// The words before the clause being typed, back across commas to the start of the previous sentence:
    /// who that sentence was about still holds for a clause that has no subject of its own yet
    /// («Ми завтра їдемо на море. Поїд…» → «Поїдемо»; owner, 2026-12-30: person and number).
    /// Слова перед реченням, яке набирають, через коми до початку попереднього речення: про кого воно було,
    /// те й стосується речення, яке ще не має власного підмета (особа й число).
    let earlierWords: [String]
    /// The user is writing this word with the keys right now, as opposed to having put the caret on a
    /// word written earlier. A word typed inside a sentence is completed like one typed at its end.
    /// Користувач саме зараз набирає це слово клавішами, а не поставив курсор на написане раніше.
    /// Слово, яке набирають усередині речення, доповнюється так само, як у його кінці.
    let typing: Bool
    /// A number written in digits right before the word (5 хвилин): it decides the noun's case and number.
    /// Число цифрами просто перед словом (5 хвилин): воно визначає відмінок і число іменника.
    let previousNumber: Int?
    /// Right after a word and one space: the text up to and including that word, so a slip in it can still
    /// be offered once the space is typed (owner, 2026-12-30: «пртваюоиво » showed no fix).
    /// Одразу після слова й одного пробілу: текст до цього слова включно, щоб його одруківку можна було
    /// запропонувати виправити й після пробілу.
    let finishedText: String?
    /// The word after this one in the same clause: what a word typed inside a sentence must lead to.
    /// Наступне слово в тому ж реченні: до нього має вести слово, набране всередині речення.
    let following: String?
    /// Punctuation and spaces selected together with the word; they stay around its replacement.
    /// Розділові знаки й пробіли, виділені разом зі словом; вони лишаються довкола заміни.
    let selectionLead: String
    let selectionTrail: String

    init?(before: String?, after: String?, selection: String?, typing: Bool = false) {
        if let selection, !selection.isEmpty {
            // A selection made by dragging often takes a comma, a quote or a space with the word; the word
            // inside is still what the user wants fixed (owner, 2026-12-30).
            // Виділення перетягуванням часто захоплює кому, лапку чи пробіл; виправити треба слово всередині.
            guard selection.prefix(57).count < 57 else { return nil }
            let lead = String(selection.prefix { !$0.isLetter })
            let trail = String(selection.dropFirst(lead.count).reversed().prefix { !$0.isLetter }.reversed())
            let core = String(selection.dropFirst(lead.count).dropLast(trail.count))
            guard !core.isEmpty, core.count < 49, lead.count <= 4, trail.count <= 4,
                  core.allSatisfy(Self.isWordCharacter),
                  !(lead + trail).contains(where: { $0.isNumber || $0.isNewline }),
                  !lead.isEmpty || before?.last.map(Self.isWordCharacter) != true,
                  !trail.isEmpty || after?.first.map(Self.isWordCharacter) != true
            else { return nil }
            text = core
            selected = true
            trailing = ""
            addsSpace = false
            self.typing = false
            finishedText = nil
            selectionLead = lead
            selectionTrail = trail
            let preceding = (before ?? "") + lead
            previousNumber = Self.precedingNumber(in: preceding)
            previous = Self.precedingWord(in: preceding)
            contextWords = Self.precedingWords(in: preceding)
            clauseWords = Self.precedingWords(in: preceding, count: Self.clauseLength)
            earlierWords = Self.earlierWords(in: preceding)
            following = Self.followingWord(in: trail + (after ?? "").prefix(64))
            return
        }
        selectionLead = ""
        selectionTrail = ""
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
        previousNumber = Self.precedingNumber(in: preceding)
        contextWords = Self.precedingWords(in: preceding)
        clauseWords = Self.precedingWords(in: preceding, count: Self.clauseLength)
        earlierWords = Self.earlierWords(in: preceding)
        var finished: String?
        if word.isEmpty {
            guard before?.last?.isWhitespace == true, previous != nil,
                  after?.first.map(Self.isWordCharacter) != true else { return nil }
            if let before, before.last == " ", before.dropLast().last?.isLetter == true {
                finished = String(before.dropLast().suffix(160))
            }
        } else {
            // A single joiner can begin the rest of a word (зв’ → зв’язок, кто- → кто-то).
            // Один апостроф чи дефіс після літери може продовжувати слово.
            let endsInJoiner = trailing.isEmpty && word.last.map(Self.isJoiner) == true
                && word.dropLast().last?.isLetter == true
            guard word.first?.isLetter == true, word.last?.isLetter == true || endsInJoiner else { return nil }
        }
        text = word
        finishedText = finished
        self.trailing = trailing
        selected = false
        addsSpace = trailing.isEmpty && after?.isEmpty != false
        self.typing = typing && trailing.isEmpty
        following = Self.followingWord(in: String((after ?? "").prefix(49 + 64).dropFirst(right.count)))
    }

    /// The word after the caret's word when only spaces separate them; punctuation ends the clause.
    /// Слово після слова біля курсора, якщо між ними лише пробіли; розділовий знак завершує речення.
    static func followingWord(in text: String) -> String? {
        let rest = text.drop(while: { $0 == " " || $0 == "\t" })
        guard rest.startIndex != text.startIndex, rest.first?.isLetter == true else { return nil }
        let word = rest.prefix(49).prefix(while: Self.isWordCharacter)
        guard word.count < 49 else { return nil }
        let trimmed = String(word.reversed().drop(while: { !$0.isLetter }).reversed())
        return trimmed.isEmpty ? nil : completionKey(trimmed)
    }

    /// The word was written earlier and the user came back to it: fixes and other forms come before
    /// completions. A word being typed, even inside a sentence, is not revised.
    /// Слово написане раніше, і користувач до нього повернувся: виправлення та інші форми йдуть перед
    /// доповненнями. Слово, яке саме набирають, хай і всередині речення, не редагується.
    var revising: Bool { !canComplete || !(addsSpace || typing) }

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

    /// A whole number of up to six digits followed only by spaces; not part of a time, a decimal or a word.
    /// Ціле число до шести цифр, після якого лише пробіли; не частина часу, дробу чи слова.
    static func precedingNumber(in text: String) -> Int? {
        let end = text.suffix(24).reversed().drop(while: { $0 == " " })
        guard end.count < text.suffix(24).count else { return nil }
        let digits = end.prefix(while: { $0.isASCII && $0.isNumber })
        guard (1...6).contains(digits.count) else { return nil }
        if let before = end.dropFirst(digits.count).first, before.isLetter || before.isNumber || ".,:/-".contains(before) {
            return nil
        }
        return Int(String(digits.reversed()))
    }

    /// Up to twelve words that stand before the current clause: the text is cut at the last punctuation
    /// mark, and words are then taken back across commas until the previous sentence begins.
    /// До дванадцяти слів перед поточним реченням: текст обрізається на останньому розділовому знаку,
    /// далі слова беруться назад через коми, доки не почнеться попереднє речення.
    static func earlierWords(in text: String) -> [String] {
        let tail = Array(text.suffix(160))
        // The current clause: word characters and spaces at the very end.
        var end = tail.count
        while end > 0, isWordCharacter(tail[end - 1]) || tail[end - 1] == " " { end -= 1 }
        guard end > 0, !tail[end - 1].isNewline else { return [] }
        var words: [String] = []
        var current: [Character] = []
        var seenWord = false
        var index = end - 1
        func flush() {
            if let first = current.last, first.isLetter { words.append(completionKey(String(current.reversed()))) }
            current.removeAll()
        }
        while index >= 0, words.count < 12 {
            let character = tail[index]
            if isWordCharacter(character) { current.append(character); seenWord = true }
            else {
                flush()
                if character.isNewline || (seenWord && ".!?…".contains(character)) { break }
            }
            index -= 1
        }
        if words.count < 12 { flush() }
        return words.reversed()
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
    static func correctionTolerance(typedLength length: Int) -> Int { length >= 8 ? 3 : length >= 4 ? 2 : 1 }

    /// Most mistakes in the letters typed so far for the strip to still offer the word they begin
    /// (прогарм → програма): one from three letters, two from six.
    /// Найбільше помилок у вже набраних літерах, за яких смуга ще пропонує слово, що з них починається.
    static func prefixTolerance(typedLength length: Int) -> Int { length >= 6 ? 2 : length >= 3 ? 1 : 0 }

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
        selectionLead + choice + selectionTrail + (addsSpace ? " " : "")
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
        // Words come early and slowly enough to stop at the one you want (owner, 2026-12-31).
        // Слова починаються рано й ідуть так повільно, щоб зупинитися на потрібному.
        if held >= .milliseconds(5_500) { return .paragraph }
        if held >= .milliseconds(3_800) { return .sentence }
        if held >= .milliseconds(800) { return .word }
        return .character
    }

    static func interval(for unit: Unit) -> Duration {
        switch unit {
        case .character: .milliseconds(55)
        case .word: .milliseconds(220)
        case .sentence: .milliseconds(320)
        case .paragraph: .milliseconds(400)
        }
    }

    static func count(in before: String, unit: Unit) -> Int {
        if unit == .character { return before.isEmpty ? 0 : 1 }
        let tail = before.reversed().prefix(64)
        let isBoundary: (Character) -> Bool
        switch unit {
        case .character: return before.isEmpty ? 0 : 1
        case .word:
            // An apostrophe is part of the word: п'ять. / Апостроф — частина слова: п'ять.
            isBoundary = { $0.isWhitespace || ($0.isPunctuation && !"'’ʼ".contains($0)) }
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

/// Which of two neighbouring keys a touch near their border means. A finger does not land exactly on a
/// key: with fixed borders a simulated typist with a spread of 0.28 key widths hits a wrong letter in 7.2%
/// of touches. Weighing the touch position against the letters the dictionary expects next brings that to
/// 2.5% (scripts/keyboard-sim README, touch model; simulated, not measured on fingers). The system
/// keyboard does the same, which is why it seems to miss less (owner, 2026-12-30).
/// Яку з двох сусідніх клавіш означає дотик біля їхньої межі. Палець не влучає точно: із жорсткими межами
/// змодельований набір із розкидом 0,28 ширини клавіші дає хибну літеру в 7,2% дотиків. Зважування місця
/// дотику проти літер, яких словник очікує далі, зменшує це до 2,5% (модель, а не вимір на пальцях).
enum KeyboardTouchModel {
    /// Touches closer to the key's centre than this share of a key width are never reassigned.
    /// Дотики, ближчі до центру клавіші за цю частку її ширини, ніколи не переназначаються.
    static let minimumOffset = 0.15
    /// Spread of touches the model assumes, in key widths, and how much the dictionary counts.
    /// Розкид дотиків, який припускає модель, у ширинах клавіші, і вага словника.
    static let spread = 0.3
    static let dictionaryWeight = 0.5
    /// Weight of a letter the dictionary does not expect at all.
    /// Вага літери, якої словник зовсім не очікує.
    static let unexpected = 500

    /// `offset` is how far the touch is from the centre of the key it landed on, towards the neighbour,
    /// in key widths (0…0.5). Weights are 1000 × log10 frequencies of the best word each letter leads to.
    /// `offset` — відстань дотику від центру клавіші в бік сусідньої, у ширинах клавіші (0…0,5).
    static func prefersNeighbour(offset: Double, keyWeight: Int?, neighbourWeight: Int?) -> Bool {
        guard offset >= minimumOffset, offset <= 0.5 else { return false }
        let gain = Double((neighbourWeight ?? unexpected) - (keyWeight ?? unexpected)) / 1_000 * 2.303 * dictionaryWeight
        return gain > (1 - 2 * offset) / (2 * spread * spread)
    }
}

/// A small layout-based tie-breaker, not a measured touch model or an autocorrect rule.
/// Невелика поправка за розкладкою, а не виміряна модель дотику чи правило автоматичної заміни.
struct KeyboardTypoModel: Sendable {
    private let neighbors: [Character: Set<Character>]
    private let paired: [Character: Character]

    init(layout: KeyboardLayout) {
        guard layout != .hindi, !layout.usesPinyin else { neighbors = [:]; paired = [:]; return }
        let rows = layout.letters.map(Array.init)
        let width = rows.map(\.count).max() ?? 0
        var points: [Character: (x: Double, y: Double)] = [:]
        for (row, letters) in rows.enumerated() {
            let offset = Double(width - letters.count) / 2
            for (column, letter) in letters.enumerated() {
                points[letter] = (Double(column) + offset, Double(row))
            }
        }
        for (letter, held) in layout.paired { points[held] = points[letter] }
        paired = layout.paired
        neighbors = points.mapValues { point in
            Set(points.compactMap { letter, other in
                let dx = point.x - other.x, dy = point.y - other.y
                return dx * dx + dy * dy <= 1.7 ? letter : nil
            })
        }
    }

    /// Letters that stand for each other in careless typing: one is a long press or a habit away.
    /// Літери, які в поспіху пишуть одна замість одної: довге натискання або звичка.
    private static let alike: [Character: Set<Character>] = [
        "е": ["ё", "є", "э"], "ё": ["е"], "є": ["е"], "э": ["е"], "и": ["і", "й", "ы"], "і": ["и", "ї"],
        "ї": ["і"], "й": ["и"], "ы": ["и"], "г": ["ґ"], "ґ": ["г"], "ь": ["ъ"], "ъ": ["ь"],
    ]

    func isNear(_ typed: Character, _ intended: Character) -> Bool { neighbors[typed]?.contains(intended) == true }
    func near(_ letter: Character) -> Set<Character> { neighbors[letter] ?? [] }

    /// How unlikely it is that `typed` was meant as `candidate`, in mistakes: an unrelated wrong letter is
    /// one, a neighbouring key, a doubled or dropped double letter, a swapped pair and a look-alike letter
    /// are less. With `prefix`, the typed letters only have to begin the candidate.
    /// Наскільки малоймовірно, що `typed` мало бути `candidate`, у помилках: чужа літера — одна, сусідня
    /// клавіша, подвоєна чи пропущена подвійна літера, переставлена пара та схожа літера — менше.
    /// З `prefix` набране має лише починати слово.
    func cost(typed: [Character], candidate: [Character], prefix: Bool = false) -> Double {
        let n = typed.count, m = candidate.count
        guard n > 0, m > 0 else { return Double(max(n, m)) }
        var rows = Array(repeating: Array(repeating: 0.0, count: m + 1), count: n + 1)
        func missing(_ j: Int) -> Double {
            let letter = candidate[j - 1]
            if letter == "'" || letter == "-" { return 0.3 }
            if j > 1, candidate[j - 2] == letter { return 0.5 }
            if j < m, candidate[j] == letter { return 0.5 }
            return letter == "ь" || letter == "ъ" ? 0.6 : 0.9
        }
        func extra(_ i: Int) -> Double {
            let letter = typed[i - 1]
            if letter == "'" || letter == "-" { return 0.3 }
            if i > 1, typed[i - 2] == letter { return 0.5 }
            if i < n, typed[i] == letter { return 0.5 }
            if (i > 1 && isNear(letter, typed[i - 2])) || (i < n && isNear(letter, typed[i])) { return 0.8 }
            return 1.0
        }
        for j in 1...m { rows[0][j] = rows[0][j - 1] + missing(j) + (j == 1 ? 0.4 : 0) }
        for i in 1...n {
            rows[i][0] = rows[i - 1][0] + extra(i) + (i == 1 ? 0.4 : 0)
            for j in 1...m {
                let a = typed[i - 1], b = candidate[j - 1]
                var replace = 0.0
                if a != b {
                    // Written without the hold: «моі» is «мої», hardly a mistake at all.
                    // Написано без утримання: «моі» — це «мої», майже не помилка.
                    let unheld = paired[a] == b
                    replace = unheld ? 0.15 : Self.alike[a]?.contains(b) == true ? 0.4 : isNear(a, b) ? 0.7 : 1.0
                    if i == 1, j == 1, !unheld { replace += 0.4 }
                }
                var best = min(rows[i - 1][j - 1] + replace, rows[i - 1][j] + extra(i), rows[i][j - 1] + missing(j))
                if i > 1, j > 1, a == candidate[j - 2], typed[i - 2] == b, a != b {
                    best = min(best, rows[i - 2][j - 2] + 0.7)
                }
                rows[i][j] = best
            }
        }
        return prefix ? (rows[n][max(1, n - 3)...].min() ?? rows[n][m]) : rows[n][m]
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
