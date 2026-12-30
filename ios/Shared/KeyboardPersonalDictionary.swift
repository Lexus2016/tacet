import Foundation

struct KeyboardDictionaryEntry: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let layout: KeyboardLayout
    let input: String
    let output: String

    init(id: UUID = UUID(), layout: KeyboardLayout, input: String, output: String) throws {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let output = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.unicodeScalars.count <= 48,
              input.first?.isLetter == true, input.last?.isLetter == true,
              input.allSatisfy({ $0.isLetter || "'’ʼ-".contains($0) }),
              !output.isEmpty, output.count <= 160, !output.contains(where: \.isNewline),
              !output.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw KeyboardDictionaryError.invalidEntry
        }
        self.id = id
        self.layout = layout
        self.input = input
        self.output = output
    }

    var key: String { KeyboardWord.completionKey(input) }
}

enum KeyboardDictionaryError: LocalizedError {
    case invalidEntry, tooManyEntries
    var errorDescription: String? {
        switch self {
        case .invalidEntry: return String(localized: "Enter one word or shortcut and a replacement of up to 160 characters.")
        case .tooManyEntries: return String(localized: "Your dictionary can contain up to 256 entries.")
        }
    }
}

struct KeyboardDictionarySettings: Codable, Equatable, Sendable {
    static let maximumEntries = 256
    var learningEnabled = true
    /// Nil (settings saved before this existed) means on.
    /// Nil (налаштування, збережені до появи цього поля) означає «увімкнено».
    var automaticCorrection: Bool?
    var correctsAutomatically: Bool { automaticCorrection ?? true }
    var generation = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    var entries: [KeyboardDictionaryEntry] = []

    mutating func add(_ entry: KeyboardDictionaryEntry) throws {
        let key = entry.key
        if let existing = entries.firstIndex(where: { $0.id == entry.id })
            ?? entries.firstIndex(where: { $0.layout == entry.layout && $0.key == key }) {
            entries = entries.enumerated().compactMap { index, value in
                if index == existing { return entry }
                if value.id == entry.id || (value.layout == entry.layout && value.key == key) { return nil }
                return value
            }
        } else {
            guard entries.count < Self.maximumEntries else { throw KeyboardDictionaryError.tooManyEntries }
            entries.append(entry)
        }
    }

    func validated() throws -> Self {
        guard entries.count <= Self.maximumEntries else { throw KeyboardDictionaryError.tooManyEntries }
        var result = self
        var ids = Set<UUID>(), keys = Set<String>()
        var clean: [KeyboardDictionaryEntry] = []
        // Validate once per entry; repeated add() made decoding a full dictionary quadratic.
        // Перевіряємо запис один раз: повторний add() робив читання повного словника квадратичним.
        for item in entries.reversed() {
            let entry = try KeyboardDictionaryEntry(id: item.id, layout: item.layout, input: item.input, output: item.output)
            let key = entry.layout.rawValue + "|" + entry.key
            guard !ids.contains(entry.id), !keys.contains(key) else { continue }
            ids.insert(entry.id)
            keys.insert(key)
            clean.append(entry)
        }
        result.entries = clean.reversed()
        return result
    }
}

/// Only explicitly selected vocabulary and one-word contexts, never complete messages.
/// Лише явно вибрані слова й однослівні контексти, жодних повних повідомлень.
struct KeyboardLearnedVocabulary: Codable, Equatable, Sendable {
    struct Word: Codable, Equatable, Sendable {
        var display: String
        var count: Int
    }
    static let maximumWords = 256
    static let maximumContexts = 128
    let generation: UUID
    var words: [String: Word] = [:]
    var contexts: [String: [String: Int]] = [:]

    mutating func record(_ text: String, after previous: String?) {
        let key = KeyboardWord.completionKey(text)
        guard let word = KeyboardWord(before: text, after: "", selection: nil), word.text == text,
              (2...40).contains(text.count) else { return }
        let count = min(1_000, (words[key]?.count ?? 0) + 1)
        words[key] = Word(display: text, count: count)
        if words.count > Self.maximumWords, let least = words.keys.min(by: {
            let a = words[$0]!.count, b = words[$1]!.count
            return a == b ? $0 < $1 : a < b
        }) { words.removeValue(forKey: least) }
        guard let previous, (2...48).contains(previous.count),
              KeyboardWord(before: previous, after: "", selection: nil)?.text == previous else { return }
        let context = KeyboardWord.completionKey(previous)
        var next = contexts[context] ?? [:]
        next[key] = min(1_000, (next[key] ?? 0) + 1)
        if next.count > 4, let least = next.keys.min(by: { (next[$0]!, $0) < (next[$1]!, $1) }) {
            next.removeValue(forKey: least)
        }
        contexts[context] = next
        if contexts.count > Self.maximumContexts, let least = contexts.keys.min(by: {
            let a = contexts[$0]!.values.reduce(0, +), b = contexts[$1]!.values.reduce(0, +)
            return a == b ? $0 < $1 : a < b
        }) { contexts.removeValue(forKey: least) }
    }

    func validated() -> Self {
        var clean = Self(generation: generation)
        for (key, word) in words.sorted(by: { $0.key < $1.key }).prefix(Self.maximumWords) {
            guard key == KeyboardWord.completionKey(word.display), (1...1_000).contains(word.count),
                  (2...40).contains(word.display.count),
                  KeyboardWord(before: word.display, after: "", selection: nil)?.text == word.display else { continue }
            clean.words[key] = word
        }
        for (previous, next) in contexts.sorted(by: { $0.key < $1.key }).prefix(Self.maximumContexts) {
            guard (2...48).contains(previous.count),
                  KeyboardWord(before: previous, after: "", selection: nil)?.text == previous else { continue }
            let safe = next.filter { clean.words[$0.key] != nil && (1...1_000).contains($0.value) }
            clean.contexts[previous] = Dictionary(uniqueKeysWithValues: safe.sorted { $0.key < $1.key }.prefix(4).map { ($0.key, $0.value) })
        }
        return clean
    }
}
