import Foundation

/// Which words follow a word (or a pair of words), kept as a few flat byte arrays instead of a dictionary
/// of arrays of strings: the 96,000 pairs of one language took 32 MB as Swift collections and take about
/// 3 MB here (measured 2026-12-30). A keyboard extension that grows past its memory limit is closed by
/// iOS, so this table is what lets the keyboard stay alive through a long session.
/// Які слова йдуть після слова (чи пари слів) — у кількох пласких масивах байтів замість словника масивів
/// рядків: 96 000 пар однієї мови займали 32 МБ як колекції Swift, а тут — близько 3 МБ. iOS закриває
/// розширення клавіатури, що перевищило межу пам'яті, тож ця таблиця дає клавіатурі пережити довгий сеанс.
struct KeyboardContextTable: Sendable {
    struct Entry: Sendable, Equatable {
        let word: String
        let count: Int
    }

    private var keyBytes: [UInt8] = []
    private var keyOffsets: [UInt32] = [0]
    private var firstEntry: [UInt32] = [0]
    private var wordBytes: [UInt8] = []
    private var wordOffsets: [UInt32] = [0]
    private var counts: [UInt32] = []

    var isEmpty: Bool { counts.isEmpty }
    var pairCount: Int { counts.count }

    init() {}

    /// Builds the table from ready pairs; used for small authored tables and as the fallback of `init(json:)`.
    /// Будує таблицю з готових пар; для малих авторських таблиць і як запасний шлях `init(json:)`.
    init(_ pairs: [String: [Entry]]) {
        for key in pairs.keys.sorted(by: { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }) {
            append(key: Array(key.utf8))
            for entry in pairs[key] ?? [] { append(word: Array(entry.word.utf8), count: entry.count) }
            closeKey()
        }
    }

    /// Reads the builder's `{"key":[{"count":N,"word":"w"},…],…}` straight from the file's bytes, without
    /// building the JSON object tree. Anything unexpected (an escape, another shape) returns nil.
    /// Читає `{"ключ":[{"count":N,"word":"с"},…],…}` збирача просто з байтів файлу, без дерева об'єктів JSON.
    /// Будь-що неочікуване (екранування, інша форма) повертає nil.
    init?(json data: Data) {
        var sorted = true
        let parsed: Bool = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
            let count = bytes.count
            var at = 0
            func skipSpace() { while at < count, bytes[at] == 0x20 || bytes[at] == 0x0A || bytes[at] == 0x0D || bytes[at] == 0x09 { at += 1 } }
            func take(_ byte: UInt8) -> Bool {
                skipSpace()
                guard at < count, bytes[at] == byte else { return false }
                at += 1
                return true
            }
            func string() -> Range<Int>? {
                guard take(0x22) else { return nil }
                let start = at
                while at < count, bytes[at] != 0x22 {
                    if bytes[at] == 0x5C { return nil }
                    at += 1
                }
                guard at < count else { return nil }
                at += 1
                return start..<(at - 1)
            }
            func number() -> Int? {
                skipSpace()
                var value = 0, digits = 0
                while at < count, bytes[at] >= 0x30, bytes[at] <= 0x39, digits < 10 {
                    value = value * 10 + Int(bytes[at] - 0x30)
                    at += 1; digits += 1
                }
                return digits > 0 ? value : nil
            }
            guard take(0x7B) else { return false }
            if take(0x7D) { return true }
            var previousKey: Range<Int>?
            repeat {
                guard let key = string(), take(0x3A), take(0x5B) else { return false }
                if let previousKey, !bytes[previousKey].lexicographicallyPrecedes(bytes[key]) { sorted = false }
                previousKey = key
                append(key: bytes[key])
                if !take(0x5D) {
                    repeat {
                        guard take(0x7B) else { return false }
                        var word: Range<Int>?, amount: Int?
                        repeat {
                            guard let name = string(), take(0x3A) else { return false }
                            if bytes[name].elementsEqual("word".utf8) {
                                guard let value = string() else { return false }
                                word = value
                            } else if bytes[name].elementsEqual("count".utf8) {
                                guard let value = number() else { return false }
                                amount = value
                            } else { return false }
                        } while take(0x2C)
                        guard take(0x7D), let word, let amount else { return false }
                        append(word: bytes[word], count: amount)
                    } while take(0x2C)
                    guard take(0x5D) else { return false }
                }
                closeKey()
            } while take(0x2C)
            return take(0x7D)
        }
        guard parsed, sorted else { return nil }
    }

    private mutating func append<Bytes: Sequence>(key: Bytes) where Bytes.Element == UInt8 {
        keyBytes.append(contentsOf: key)
        keyOffsets.append(UInt32(keyBytes.count))
    }

    private mutating func append<Bytes: Sequence>(word: Bytes, count: Int) where Bytes.Element == UInt8 {
        wordBytes.append(contentsOf: word)
        wordOffsets.append(UInt32(wordBytes.count))
        counts.append(UInt32(clamping: max(0, count)))
    }

    private mutating func closeKey() { firstEntry.append(UInt32(counts.count)) }

    /// Entries of a key, by binary search over the sorted keys.
    /// Записи ключа — двійковим пошуком серед упорядкованих ключів.
    private func entries(of key: String) -> Range<Int>? {
        var low = 0, high = keyOffsets.count - 1
        var query = key
        return query.withUTF8 { wanted -> Range<Int>? in
            while low < high {
                let middle = (low + high) / 2
                let stored = keyBytes[Int(keyOffsets[middle])..<Int(keyOffsets[middle + 1])]
                if stored.elementsEqual(wanted) { return Int(firstEntry[middle])..<Int(firstEntry[middle + 1]) }
                if stored.lexicographicallyPrecedes(wanted) { low = middle + 1 } else { high = middle }
            }
            return nil
        }
    }

    private func word(_ entry: Int) -> ArraySlice<UInt8> { wordBytes[Int(wordOffsets[entry])..<Int(wordOffsets[entry + 1])] }

    /// The words that follow `key`, most frequent first; nil when the key is unknown.
    /// Слова після `key`, від найчастішого; nil, якщо ключа немає.
    subscript(key: String) -> [Entry]? {
        entries(of: key).map { range in
            range.map { Entry(word: String(decoding: word($0), as: UTF8.self), count: Int(counts[$0])) }
        }
    }

    /// How often `following` comes after `key`, without creating any strings.
    /// Як часто `following` іде після `key`, без створення рядків.
    func count(after key: String, of following: String) -> Int? {
        guard let range = entries(of: key) else { return nil }
        var wanted = following
        return wanted.withUTF8 { bytes in
            range.first { word($0).elementsEqual(bytes) }.map { Int(counts[$0]) }
        }
    }
}
