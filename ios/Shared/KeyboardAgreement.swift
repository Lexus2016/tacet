import Foundation

/// Which word endings follow a given word (or a word ending) in the language's corpus.
/// It only reorders suggestions toward the inflected form that fits the context — case after a
/// preposition, person after a pronoun, gender after an adjective. It never replaces text.
/// Які закінчення йдуть після слова (чи закінчення слова) у корпусі мови. Модель лише змінює
/// порядок підказок на користь форми з потрібним відмінком, особою чи родом; текст не замінює.
struct KeyboardAgreementModel: Sendable {
    struct Table: Sendable {
        let total: Int
        let endings: [String: Int]
        let finals: [String: Int]
    }

    private struct File: Decodable {
        struct Entry: Decodable { let total: Int; let endings: [String: Int] }
        let version: Int
        let weight: Int
        let suffix: Int
        let minimum_length: Int
        let words: [String: Entry]
        let endings: [String: Entry]
    }

    /// Largest change to a candidate's rank: well below authored and phrase context boosts.
    /// Найбільша зміна рейтингу: значно менша за бонуси авторського та фразового контексту.
    static let maximumBoost = 1_200

    let weight: Int
    private let suffixLength: Int
    private let minimumLength: Int
    private let words: [String: Table]
    private let endings: [String: Table]
    private let globalEndings: [String: Int]
    private let globalFinals: [String: Int]
    private let globalTotal: Int

    init?(data: Data) {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == 1,
              file.weight > 0, (1...4).contains(file.suffix), file.minimum_length > file.suffix else { return nil }
        func table(_ entry: File.Entry) -> Table {
            var finals: [String: Int] = [:]
            for (ending, count) in entry.endings { finals[Self.tail(ending, 1), default: 0] += count }
            return Table(total: max(1, entry.total), endings: entry.endings, finals: finals)
        }
        weight = file.weight
        suffixLength = file.suffix
        minimumLength = file.minimum_length
        words = file.words.mapValues(table)
        endings = file.endings.mapValues(table)
        var global: [String: Int] = [:]
        for entry in file.endings.values { for (ending, count) in entry.endings { global[ending, default: 0] += count } }
        var finals: [String: Int] = [:]
        for (ending, count) in global { finals[Self.tail(ending, 1), default: 0] += count }
        globalEndings = global
        globalFinals = finals
        globalTotal = max(1, global.values.reduce(0, +))
    }

    static func bundled(for layout: KeyboardLayout) -> Self? {
        layout.resourceURL("agreement-\(layout.rawValue)", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
            .flatMap { Self(data: $0) }
    }

    /// Rank adjustment for `candidate` after `previous`, both completion keys. Zero without data.
    /// Поправка рейтингу для слова після попереднього; без даних — нуль.
    func boost(after previous: String?, candidate: String) -> Int {
        guard let previous, let score = score(after: previous, candidate: candidate) else { return 0 }
        let value = Int((Double(weight) * score).rounded())
        return min(Self.maximumBoost, max(-Self.maximumBoost, value))
    }

    /// Log lift of the candidate's ending after `previous` over the ending's overall share,
    /// averaged over the two-character and one-character endings (the builder's definition).
    /// Логарифм підйому частоти закінчення після попереднього слова відносно загальної частоти.
    func score(after previous: String, candidate: String) -> Double? {
        guard candidate.unicodeScalars.count >= minimumLength, let table = table(after: previous) else { return nil }
        let ending = Self.tail(candidate, suffixLength)
        // The builder keeps only each context's most frequent endings, so a missing ending is unknown,
        // not unseen: scoring it as zero count punished «з реальності» and rewarded «їй передавач».
        // Збирач зберігає лише найчастіші закінчення контексту, тож відсутнє закінчення невідоме, а не
        // небачене: нульова частота карала «з реальності» й підносила «їй передавач».
        guard table.endings[ending] != nil else { return nil }
        let final = Self.tail(candidate, 1)
        let vocabulary = Double(table.endings.count + 50)
        let pair = log((Double(table.endings[ending] ?? 0) + 0.5) / (Double(table.total) + 0.5 * vocabulary))
        let single = log((Double(table.finals[final] ?? 0) + 0.5) / (Double(table.total) + 20))
        let total = Double(globalTotal)
        let pairLift = pair - log((Double(globalEndings[ending] ?? 0) + 0.5) / total)
        let singleLift = single - log((Double(globalFinals[final] ?? 0) + 0.5) / total)
        return 0.5 * pairLift + 0.5 * singleLift
    }

    private func table(after previous: String) -> Table? {
        if let table = words[previous] { return table }
        guard previous.unicodeScalars.count >= minimumLength else { return nil }
        return endings[Self.tail(previous, suffixLength)]
    }

    // The builder slices Unicode scalars of NFC lowercase text; completion keys share that form.
    // Збирач бере скаляри Unicode тексту NFC у нижньому регістрі; ключі підказок мають ту саму форму.
    private static func tail(_ text: String, _ count: Int) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text.unicodeScalars.suffix(count))
        return String(scalars)
    }
}
