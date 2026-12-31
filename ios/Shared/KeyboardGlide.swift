import Foundation

/// Swipe typing: the path of a finger over the letter keys, in key pitches (a key of the top row is one
/// unit wide, a row is one unit high), and how well a word explains it.
/// Набір свайпом: шлях пальця літерними клавішами в кроках клавіш (клавіша верхнього ряду має ширину
/// одиниця, ряд — висоту одиниця) і те, наскільки добре слово його пояснює.
struct KeyboardGlidePath: Sendable {
    struct Point: Sendable, Equatable {
        var x: Double
        var y: Double
        func distance(to other: Point) -> Double { ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot() }
    }

    static let samples = 40
    /// How far from a key the path may pass and still have meant it.
    /// Як далеко від клавіші може пройти шлях, щоб вона ще малася на увазі.
    static let reach = 1.2
    static let endReach = 1.5
    /// Rank points per squared pitch of mean distance between the path and the word's own path.
    /// Пункти рейтингу за квадрат середньої відстані між шляхом пальця і шляхом слова.
    static let distancePenalty = 14_000.0

    let points: [Point]
    private let even: [Point]
    private let keys: [UInt32: Point]
    /// For every letter, the first point at or after an index that comes within reach of its key.
    /// Для кожної літери — перша точка від заданої, що проходить у межах досяжності її клавіші.
    private let firstNear: [UInt32: [Int]]
    private let starts: Set<UInt32>
    private let ends: Set<UInt32>

    /// Nil when the path is too short to be a word.
    init?(points raw: [Point], keys: [Character: Point]) {
        guard raw.count >= 3, let first = raw.first, let last = raw.last else { return nil }
        let even = Self.resampled(raw, count: 96)
        var centres: [UInt32: Point] = [:]
        for (letter, point) in keys {
            for scalar in String(letter).unicodeScalars { centres[scalar.value] = point }
        }
        var near: [UInt32: [Int]] = [:]
        for (letter, centre) in centres {
            var next = Int.max
            var table = Array(repeating: Int.max, count: even.count)
            for index in even.indices.reversed() {
                if even[index].distance(to: centre) <= Self.reach { next = index }
                table[index] = next
            }
            near[letter] = table
        }
        points = even
        self.even = Self.resampled(raw, count: Self.samples)
        self.keys = centres
        firstNear = near
        starts = Set(centres.filter { $0.value.distance(to: first) <= Self.endReach }.keys)
        ends = Set(centres.filter { $0.value.distance(to: last) <= Self.endReach }.keys)
    }

    static func resampled(_ points: [Point], count: Int) -> [Point] {
        guard let first = points.first, count > 1 else { return points }
        let total = zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        guard total > 0 else { return Array(repeating: first, count: count) }
        let step = total / Double(count - 1)
        var result = [first], travelled = 0.0, target = step
        for (a, b) in zip(points, points.dropFirst()) {
            let length = a.distance(to: b)
            while length > 0, travelled + length >= target, result.count < count {
                let part = (target - travelled) / length
                result.append(.init(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part))
                target += step
            }
            travelled += length
        }
        while result.count < count { result.append(points[points.count - 1]) }
        return result
    }

    func startsNear(_ letter: UInt32) -> Bool { starts.contains(letter) }
    func endsNear(_ letter: UInt32) -> Bool { ends.contains(letter) }
    func hasKey(_ letter: UInt32) -> Bool { keys[letter] != nil }

    /// The point where the path next comes near a letter, or nil if it never does.
    func next(_ letter: UInt32, from index: Int) -> Int? {
        guard let value = firstNear[letter]?[index], value != Int.max else { return nil }
        return value
    }

    /// Mean squared distance between the path and the straight path through the word's keys.
    /// Середній квадрат відстані між шляхом пальця й прямим шляхом клавішами слова.
    func mismatch(_ word: String) -> Double {
        var ideal: [Point] = []
        for scalar in word.unicodeScalars {
            guard let key = keys[scalar.value], ideal.last != key else { continue }
            ideal.append(key)
        }
        guard !ideal.isEmpty else { return .infinity }
        let other = ideal.count == 1 ? Array(repeating: ideal[0], count: Self.samples) : Self.resampled(ideal, count: Self.samples)
        var sum = 0.0
        for (a, b) in zip(even, other) { sum += (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) }
        return sum / Double(Self.samples)
    }

    /// Frequency less what the mismatch costs. / Частота мінус ціна розбіжності.
    func score(_ candidate: KeyboardLexiconIndex.Candidate) -> Int {
        candidate.frequency - Int(min(1e7, mismatch(candidate.word) * Self.distancePenalty))
    }
}
