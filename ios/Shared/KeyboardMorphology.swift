import Foundation

/// Authored Ukrainian/Russian grammar applied to the keyboard's own lexicon: paradigms, lemmas
/// induced from shipped word forms, prepositions with the cases they govern, subject pronouns and
/// closed-class words. It tells whether a word form fits the previous word (case after a
/// preposition, person and gender after a subject pronoun, case and number after an adjective) and
/// lists the other forms of the same word. Built by scripts/keyboard-morphology.py.
/// Власна граматика української та російської над лексиконом клавіатури: парадигми, леми, виведені з
/// наявних форм, прийменники з відмінками, займенники-підмети, закриті класи слів. Визначає, чи пасує
/// форма до попереднього слова, і перелічує інші форми того самого слова.
struct KeyboardMorphology: Sendable {
    struct Tag: Sendable, Equatable {
        let pos: String
        let grammaticalCase: String
        let number: String
        let gender: String
        let person: String
        let tense: String
    }

    struct Reading: Sendable {
        let lemma: Int?
        let tag: Tag
    }

    enum Constraint: Sendable {
        case governedCases(Set<String>)
        case subject(person: String, number: String, gender: String)
        case modifier([Tag])
    }

    private struct Slot: Sendable { let ending: String; let tag: Int }
    private struct Lemma: Sendable { let stem: String; let paradigm: Int; let exceptions: [Int: String] }
    private struct Location: Sendable { let owner: Int; let slot: Int }

    let weight: Int
    private let tags: [Tag]
    private let paradigms: [[Slot]]
    private let lemmas: [Lemma]
    private let lemmaIndex: [String: Int]
    private let endingIndex: [String: [Location]]
    private let exceptionIndex: [String: [Location]]
    private let longestEnding: Int
    private let closed: [String: [Int]]
    private let government: [String: Set<String>]
    private let subjects: [String: (String, String, String)]
    private let standalone: Set<String>

    init?(data: Data) {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              file["version"] as? Int == 1, let weight = file["weight"] as? Int, weight > 0,
              let rawTags = file["tags"] as? [String],
              let rawParadigms = file["paradigms"] as? [String: [[Any]]],
              let rawLemmas = file["lemmas"] as? [[Any]],
              let rawClosed = file["closed"] as? [String: [Int]],
              let rawGovernment = file["government"] as? [String: [String]],
              let rawSubjects = file["subjects"] as? [String: [String]],
              let rawStandalone = file["standalone"] as? [String] else { return nil }
        var parsedTags: [Tag] = []
        for raw in rawTags {
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 6 else { return nil }
            parsedTags.append(Tag(pos: parts[0], grammaticalCase: parts[1], number: parts[2],
                                  gender: parts[3], person: parts[4], tense: parts[5]))
        }
        var paradigmIDs: [String: Int] = [:]
        var parsedParadigms: [[Slot]] = []
        var endings: [String: [Location]] = [:]
        var longest = 0
        for id in rawParadigms.keys.sorted() {
            var slots: [Slot] = []
            for raw in rawParadigms[id] ?? [] {
                guard raw.count == 2, let ending = raw[0] as? String, let tag = raw[1] as? Int,
                      tag < parsedTags.count else { return nil }
                slots.append(Slot(ending: ending, tag: tag))
            }
            paradigmIDs[id] = parsedParadigms.count
            for (index, slot) in slots.enumerated() where slot.tag >= 0 {
                endings[slot.ending, default: []].append(Location(owner: parsedParadigms.count, slot: index))
                longest = max(longest, slot.ending.unicodeScalars.count)
            }
            parsedParadigms.append(slots)
        }
        var parsedLemmas: [Lemma] = []
        var keys: [String: Int] = [:]
        var exceptions: [String: [Location]] = [:]
        for raw in rawLemmas {
            guard raw.count >= 2, let stem = raw[0] as? String, let id = raw[1] as? String,
                  let paradigm = paradigmIDs[id] else { return nil }
            var forms: [Int: String] = [:]
            for item in raw.dropFirst(2) {
                guard let pair = item as? [Any], pair.count == 2, let slot = pair[0] as? Int,
                      let form = pair[1] as? String, slot < parsedParadigms[paradigm].count else { return nil }
                forms[slot] = form
                if parsedParadigms[paradigm][slot].tag >= 0 {
                    exceptions[form, default: []].append(Location(owner: parsedLemmas.count, slot: slot))
                }
            }
            keys[Self.lemmaKey(stem, paradigm)] = parsedLemmas.count
            parsedLemmas.append(Lemma(stem: stem, paradigm: paradigm, exceptions: forms))
        }
        var parsedSubjects: [String: (String, String, String)] = [:]
        for (word, value) in rawSubjects {
            guard value.count == 3 else { return nil }
            parsedSubjects[word] = (value[0], value[1], value[2])
        }
        self.weight = weight
        tags = parsedTags
        paradigms = parsedParadigms
        lemmas = parsedLemmas
        lemmaIndex = keys
        endingIndex = endings
        exceptionIndex = exceptions
        longestEnding = longest
        closed = rawClosed
        government = rawGovernment.mapValues(Set.init)
        subjects = parsedSubjects
        standalone = Set(rawStandalone)
    }

    static func bundled(for layout: KeyboardLayout) -> Self? {
        layout.resourceURL("morphology-\(layout.rawValue)", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
            .flatMap { Self(data: $0) }
    }

    /// Lowercase NFC with one apostrophe and ё folded to е, as the builder writes its keys.
    /// Нижній регістр NFC, один апостроф, ё → е — так, як ключі записує збирач.
    static func key(_ word: String) -> String {
        KeyboardWord.completionKey(word).replacingOccurrences(of: "ё", with: "е")
    }

    func analyse(_ word: String) -> [Reading] {
        let key = Self.key(word)
        if let labels = closed[key] { return labels.map { Reading(lemma: nil, tag: tags[$0]) } }
        let scalars = Array(key.unicodeScalars)
        guard scalars.count >= 3 else { return [] }
        var readings: [Reading] = []
        for size in 0...min(longestEnding, scalars.count - 2) {
            var stemView = String.UnicodeScalarView(), endingView = String.UnicodeScalarView()
            stemView.append(contentsOf: scalars[..<(scalars.count - size)])
            endingView.append(contentsOf: scalars[(scalars.count - size)...])
            let stem = String(stemView)
            for location in endingIndex[String(endingView)] ?? [] {
                guard let lemma = lemmaIndex[Self.lemmaKey(stem, location.owner)],
                      lemmas[lemma].exceptions[location.slot] == nil else { continue }
                readings.append(Reading(lemma: lemma, tag: tags[paradigms[location.owner][location.slot].tag]))
            }
        }
        for location in exceptionIndex[key] ?? [] {
            let tag = paradigms[lemmas[location.owner].paradigm][location.slot].tag
            readings.append(Reading(lemma: location.owner, tag: tags[tag]))
        }
        return readings
    }

    /// Every form of a lemma with its grammatical tag, in folded spelling.
    /// Усі форми леми з граматичними тегами.
    func forms(of lemma: Int) -> [(form: String, tag: Tag)] {
        let entry = lemmas[lemma]
        return paradigms[entry.paradigm].enumerated().compactMap { index, slot in
            slot.tag < 0 ? nil : (entry.exceptions[index] ?? entry.stem + slot.ending, tags[slot.tag])
        }
    }

    func constraint(after previous: String?) -> Constraint? {
        guard let previous else { return nil }
        let key = Self.key(previous)
        if let cases = government[key] { return .governedCases(cases) }
        if let subject = subjects[key] { return .subject(person: subject.0, number: subject.1, gender: subject.2) }
        guard !standalone.contains(key) else { return nil }
        let readings = analyse(key)
        guard !readings.isEmpty, readings.allSatisfy({ $0.tag.pos == "A" }) else { return nil }
        return .modifier(readings.map(\.tag))
    }

    /// +1 when some reading fits, -1 when every reading is of the constrained kind and none fits,
    /// 0 when the word is unknown or ambiguous with an unconstrained reading.
    /// +1 — якщо якийсь розбір пасує; -1 — якщо всі розбори підлягають обмеженню й жоден не пасує;
    /// 0 — якщо слово невідоме або має розбір, якого обмеження не стосується.
    func verdict(_ constraint: Constraint, for word: String) -> Int {
        let readings = analyse(word)
        guard !readings.isEmpty else { return 0 }
        let relevant = readings.filter { Self.isRelevant($0.tag, to: constraint) }
        guard !relevant.isEmpty else { return 0 }
        if relevant.contains(where: { Self.fits($0.tag, constraint) }) { return 1 }
        return relevant.count == readings.count ? -1 : 0
    }

    func boost(_ constraint: Constraint?, candidate: String) -> Int {
        constraint.map { weight * verdict($0, for: candidate) } ?? 0
    }

    private static func isRelevant(_ tag: Tag, to constraint: Constraint) -> Bool {
        switch constraint {
        case .governedCases: ["N", "A", "P"].contains(tag.pos) && !tag.grammaticalCase.isEmpty
        case .subject: tag.pos == "V" && ["pres", "fut", "past"].contains(tag.tense)
        case .modifier: ["N", "A"].contains(tag.pos) && !tag.grammaticalCase.isEmpty
        }
    }

    private static func fits(_ tag: Tag, _ constraint: Constraint) -> Bool {
        switch constraint {
        case .governedCases(let cases):
            return cases.contains(tag.grammaticalCase)
        case .subject(let person, let number, let gender):
            if tag.tense == "past" {
                return tag.number == number && (number == "pl" || gender.isEmpty || tag.gender == gender)
            }
            return tag.person == person && tag.number == number
        case .modifier(let modifiers):
            // Nouns agree in case and number; adjectives in the singular also agree in gender.
            // Іменник узгоджується у відмінку й числі; прикметник в однині — ще й у роді.
            return modifiers.contains { modifier in
                tag.grammaticalCase == modifier.grammaticalCase && tag.number == modifier.number
                    && (tag.pos == "N" || modifier.number == "pl" || tag.gender.isEmpty
                        || modifier.gender.isEmpty || tag.gender == modifier.gender)
            }
        }
    }

    private static func lemmaKey(_ stem: String, _ paradigm: Int) -> String { "\(paradigm)\u{1F}\(stem)" }
}
