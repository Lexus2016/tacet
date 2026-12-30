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
        /// A noun subject: third person, with the noun's number and (singular) gender. It only ranks
        /// forms; unlike a pronoun it never pushes a contradicting verb below context.
        /// Іменник-підмет: третя особа, число й (в однині) рід іменника. Лише впорядковує форми й,
        /// на відміну від займенника, не опускає невідповідне дієслово нижче контексту.
        case nounSubject(number: String, gender: String)
        case modifier([Tag])
        /// A noun counted by a numeral or a number: its case and, unless empty, its number (два квитки,
        /// п'ять хвилин, 3 дні).
        /// Іменник після числівника чи числа: відмінок і, якщо задано, число.
        case counted(cases: Set<String>, number: String)
        /// A verb after a word that takes the infinitive (хочу поїхати, треба зробити).
        /// Дієслово після слова, що вимагає інфінітива.
        case infinitive

        var isSubject: Bool {
            switch self {
            case .subject, .nounSubject: true
            case .governedCases, .modifier, .counted, .infinitive: false
            }
        }
    }

    private struct Slot: Sendable { let ending: String; let tag: Int }
    private struct Location: Sendable { let owner: Int; let slot: Int }

    let weight: Int
    private let tags: [Tag]
    private let paradigms: [[Slot]]
    // Lemmas are sorted by stem and kept as flat arrays (all stems in one byte buffer): 36,000 lemmas as
    // structs with strings and a dictionary keyed by string took 10.7 MB, these arrays take about 1 MB.
    // Леми впорядковані за основою і лежать у пласких масивах: 36 000 лем як структури з рядками та словник
    // із рядковими ключами займали 10,7 МБ, ці масиви — близько 1 МБ.
    private let stemBytes: [UInt8]
    private let stemOffsets: [UInt32]
    private let lemmaParadigm: [UInt16]
    private let lemmaExceptions: [Int32: [Int: String]]
    private let endingIndex: [String: [Location]]
    private let exceptionIndex: [String: [Location]]
    private let longestEnding: Int
    private let closed: [String: [Int]]
    private let government: [String: Set<String>]
    private let subjects: [String: (String, String, String)]
    private let standalone: Set<String>
    private let counted: [String: (cases: Set<String>, number: String)]
    private let infinitiveAfter: Set<String>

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
        var rows: [(stem: [UInt8], paradigm: Int, forms: [Int: String])] = []
        rows.reserveCapacity(rawLemmas.count)
        for raw in rawLemmas {
            guard raw.count >= 2, let stem = raw[0] as? String, let id = raw[1] as? String,
                  let paradigm = paradigmIDs[id], paradigm <= Int(UInt16.max) else { return nil }
            var forms: [Int: String] = [:]
            for item in raw.dropFirst(2) {
                guard let pair = item as? [Any], pair.count == 2, let slot = pair[0] as? Int,
                      let form = pair[1] as? String, slot < parsedParadigms[paradigm].count else { return nil }
                forms[slot] = form
            }
            rows.append((Array(stem.utf8), paradigm, forms))
        }
        rows.sort { $0.stem == $1.stem ? $0.paradigm < $1.paradigm : $0.stem.lexicographicallyPrecedes($1.stem) }
        var bytes: [UInt8] = [], offsets: [UInt32] = [0], owners: [UInt16] = []
        var sparse: [Int32: [Int: String]] = [:]
        var exceptions: [String: [Location]] = [:]
        for (index, row) in rows.enumerated() {
            bytes.append(contentsOf: row.stem)
            offsets.append(UInt32(bytes.count))
            owners.append(UInt16(row.paradigm))
            if !row.forms.isEmpty { sparse[Int32(index)] = row.forms }
            for (slot, form) in row.forms where parsedParadigms[row.paradigm][slot].tag >= 0 {
                exceptions[form, default: []].append(Location(owner: index, slot: slot))
            }
        }
        var parsedSubjects: [String: (String, String, String)] = [:]
        for (word, value) in rawSubjects {
            guard value.count == 3 else { return nil }
            parsedSubjects[word] = (value[0], value[1], value[2])
        }
        self.weight = weight
        tags = parsedTags
        paradigms = parsedParadigms
        stemBytes = bytes
        stemOffsets = offsets
        lemmaParadigm = owners
        lemmaExceptions = sparse
        endingIndex = endings
        exceptionIndex = exceptions
        longestEnding = longest
        closed = rawClosed
        government = rawGovernment.mapValues(Set.init)
        subjects = parsedSubjects
        standalone = Set(rawStandalone)
        var parsedCounted: [String: (cases: Set<String>, number: String)] = [:]
        for (word, value) in file["counted"] as? [String: [String]] ?? [:] where value.count == 2 {
            parsedCounted[word] = (Set(value[0].split(separator: ",").map(String.init)), value[1])
        }
        counted = parsedCounted
        infinitiveAfter = Set(file["infinitive_after"] as? [String] ?? [])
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
            guard let locations = endingIndex[String(endingView)], let range = lemmas(withStem: String(stemView)) else { continue }
            for location in locations {
                guard let lemma = range.first(where: { Int(lemmaParadigm[$0]) == location.owner }),
                      lemmaExceptions[Int32(lemma)]?[location.slot] == nil else { continue }
                readings.append(Reading(lemma: lemma, tag: tags[paradigms[location.owner][location.slot].tag]))
            }
        }
        for location in exceptionIndex[key] ?? [] {
            let tag = paradigms[Int(lemmaParadigm[location.owner])][location.slot].tag
            readings.append(Reading(lemma: location.owner, tag: tags[tag]))
        }
        return readings
    }

    /// Every form of a lemma with its grammatical tag, in folded spelling.
    /// Усі форми леми з граматичними тегами.
    func forms(of lemma: Int) -> [(form: String, tag: Tag)] {
        let stem = String(decoding: stemBytes[Int(stemOffsets[lemma])..<Int(stemOffsets[lemma + 1])], as: UTF8.self)
        let exceptions = lemmaExceptions[Int32(lemma)]
        return paradigms[Int(lemmaParadigm[lemma])].enumerated().compactMap { index, slot in
            slot.tag < 0 ? nil : (exceptions?[index] ?? stem + slot.ending, tags[slot.tag])
        }
    }

    /// The lemmas that share a stem (one per paradigm), by binary search over the sorted stems.
    /// Леми зі спільною основою (по одній на парадигму) — двійковим пошуком серед упорядкованих основ.
    private func lemmas(withStem stem: String) -> Range<Int>? {
        var query = stem
        return query.withUTF8 { wanted -> Range<Int>? in
            var low = 0, high = lemmaParadigm.count
            while low < high {
                let middle = (low + high) / 2
                if stemBytes[Int(stemOffsets[middle])..<Int(stemOffsets[middle + 1])].lexicographicallyPrecedes(wanted) {
                    low = middle + 1
                } else { high = middle }
            }
            var end = low
            while end < lemmaParadigm.count,
                  stemBytes[Int(stemOffsets[end])..<Int(stemOffsets[end + 1])].elementsEqual(wanted) { end += 1 }
            return end > low ? low..<end : nil
        }
    }

    func constraint(after previous: String?) -> Constraint? {
        guard let previous else { return nil }
        let key = Self.key(previous)
        if let cases = government[key] { return .governedCases(cases) }
        if let subject = subjects[key] { return .subject(person: subject.0, number: subject.1, gender: subject.2) }
        if let count = counted[key] { return .counted(cases: count.cases, number: count.number) }
        if infinitiveAfter.contains(key) { return .infinitive }
        guard !standalone.contains(key) else { return nil }
        let readings = analyse(key)
        guard !readings.isEmpty, readings.allSatisfy({ $0.tag.pos == "A" }) else { return nil }
        return .modifier(readings.map(\.tag))
    }

    /// The subject of the clause being typed, read from up to ten preceding words. A subject pronoun
    /// wins; without one, a noun that is unambiguously nominative gives the verb its gender and number.
    /// Lets «ви вже зроби» and «ви в нірвану зливає» prefer the forms that agree with «ви», and
    /// «моя сестра вчора мені сказ» prefer «сказала».
    /// Підмет речення, прочитаний з до десяти попередніх слів. Займенник-підмет має перевагу; без нього
    /// іменник, що однозначно стоїть у називному, задає дієслову рід і число.
    func subjectConstraint(in clause: [String]) -> Constraint? {
        infinitiveConstraint(in: clause) ?? pronounSubject(in: clause) ?? nounSubject(in: clause)
    }

    /// Who the earlier sentence or clause was about, for a clause that has no subject yet: its subject
    /// pronoun, else a noun that is certainly its subject, else the person, number and gender its own verb
    /// shows («Купили вчора квитки. Поїд…» → plural). It only favours agreeing verbs, never rules any out.
    /// Про кого було попереднє речення — для речення, яке ще не має підмета: займенник-підмет, інакше
    /// іменник, що напевно є підметом, інакше особа, число й рід його власного дієслова.
    /// Лише надає перевагу узгодженим дієсловам і ніколи нічого не відкидає.
    func carriedSubject(in words: [String]) -> Constraint? {
        guard !words.isEmpty else { return nil }
        let keys = words.map(Self.key)
        if let subject = keys.lazy.compactMap({ self.subjects[$0] }).first {
            return .subject(person: subject.0, number: subject.1, gender: subject.2)
        }
        let analysed = keys.map { analyse($0) }
        let verb = analysed.firstIndex(where: Self.isFiniteVerb)
        // A noun counts only when a verb follows it: «Перевір все ще раз.» has no subject at all.
        // Іменник рахується лише тоді, коли після нього є дієслово: у «Перевір все ще раз.» підмета немає.
        if let verb, let noun = nounSubject(in: Array(keys[..<verb])) {
            if case .nounSubject(let number, let gender) = noun { return .subject(person: "3", number: number, gender: gender) }
        }
        guard let verb else { return nil }
        let tags = analysed[verb].map(\.tag)
        guard let first = tags.first, tags.allSatisfy({ $0.number == first.number }) else { return nil }
        let person = tags.allSatisfy { $0.person == first.person } ? first.person : ""
        let gender = tags.allSatisfy { $0.gender == first.gender } ? first.gender : ""
        guard !first.number.isEmpty, !person.isEmpty || first.tense == "past" else { return nil }
        return .subject(person: person, number: first.number, gender: gender)
    }

    /// The noun after a number written in digits: 1 квиток, 3 квитки, 5 квитків, 11 квитків, 21 квиток.
    /// Іменник після числа цифрами.
    func constraint(afterNumber number: Int) -> Constraint? {
        guard !counted.isEmpty else { return nil }
        let tens = number % 100, units = number % 10
        let sample = (11...14).contains(tens) || units == 0 || units >= 5 ? ["п'ять", "пять"]
            : units == 1 ? ["один"] : ["два"]
        return sample.lazy.compactMap { self.counted[$0] }.first.map { .counted(cases: $0.cases, number: $0.number) }
    }

    /// A word that takes the infinitive earlier in the clause, with no verb after it yet
    /// (ти можеш мені … подзвонити): the verb being typed is that infinitive, not a form agreeing with «ти».
    /// Слово, що вимагає інфінітива, раніше в реченні, після якого ще немає дієслова: дієслово, яке
    /// набирають, і є цим інфінітивом, а не формою, узгодженою з підметом.
    private func infinitiveConstraint(in clause: [String]) -> Constraint? {
        for word in clause.suffix(4).reversed() {
            let key = Self.key(word)
            if infinitiveAfter.contains(key) { return .infinitive }
            if analyse(key).contains(where: { $0.tag.pos == "V" }) || government[key] != nil { return nil }
        }
        return nil
    }

    /// The nearest subject pronoun, unless a finite verb stands between it and the caret (that verb
    /// already took the subject).
    /// Найближчий займенник-підмет, якщо між ним і курсором немає дієслова в особовій формі
    /// (воно вже узгоджене з підметом).
    private func pronounSubject(in clause: [String]) -> Constraint? {
        for word in clause.reversed() {
            let key = Self.key(word)
            if let subject = subjects[key] { return .subject(person: subject.0, number: subject.1, gender: subject.2) }
            if Self.isFiniteVerb(analyse(key)) { return nil }
        }
        return nil
    }

    /// Conjunctions that can join two subjects or start a new clause without a comma.
    /// Сполучники, що можуть з'єднувати два підмети або починати нове речення без коми.
    private static let coordinators: Set<String> = ["і", "й", "та", "або", "чи", "и", "или"]

    /// The nearest noun whose every reading is the same nominative, as the clause's subject. It is
    /// conservative on purpose: a noun whose nominative looks like another case (стіл, сестри), a
    /// conjunction between the noun and the caret, a noun joined to another by a conjunction, or a finite
    /// verb in between all mean the subject is not certain, so nothing is imposed.
    /// Найближчий іменник, усі розбори якого — той самий називний, як підмет. Свідомо обережно: іменник,
    /// чий називний збігається з іншим відмінком (стіл, сестри), сполучник між іменником і курсором,
    /// іменник, з'єднаний з іншим сполучником, або дієслово між ними означають, що підмет не певний.
    /// Common adverbs and particles the lexicon also reads as nouns (checked on about fifty frequent ones);
    /// they are never a subject, and they do not stand in the way of one.
    /// Поширені прислівники й частки, які лексикон читає ще й як іменники (перевірено близько п'ятдесяти
    /// частих); вони ніколи не підмет і не заважають підмету.
    private static let readAsNounsByMistake: Set<String> =
        ["зараз", "часто", "раніше", "пізніше", "ось", "може", "особливо"]

    private func nounSubject(in clause: [String]) -> Constraint? {
        let words = clause.map(Self.key)
        for index in words.indices.reversed() {
            let key = words[index]
            if Self.coordinators.contains(key) { return nil }
            if Self.readAsNounsByMistake.contains(key) { continue }
            let readings = analyse(key)
            if Self.isFiniteVerb(readings) { return nil }
            // A word a preposition governs (з Києва, у моїй сумці) is not in the nominative, whatever the
            // lexicon's guess says of a form like «Києва».
            // Слово, кероване прийменником (з Києва, у моїй сумці), не в називному, що б не вгадав лексикон.
            if isGoverned(words, at: index) { continue }
            if let tag = Self.unambiguousNominative(readings) {
                if index > 0, Self.coordinators.contains(words[index - 1]) { return nil }
                return .nounSubject(number: tag.number, gender: tag.number == "sg" ? tag.gender : "")
            }
            // Masculine and plural nouns read the same in the nominative and the accusative. Such a noun is
            // taken as the subject only at the start of a clause that is fully in view, as its first noun:
            // nothing before it but modifiers, adverbs and the like. That keeps an adverb the lexicon reads
            // as a noun (зараз) from taking the place of the real subject (діти зараз …).
            // Чоловічі та множинні іменники однакові в називному й знахідному. Такий іменник — підмет лише
            // на початку речення, видимого повністю, і як його перший іменник: перед ним лише означення,
            // прислівники тощо. Так прислівник, який лексикон читає як іменник (зараз), не займе місце
            // справжнього підмета (діти зараз …).
            if let tag = Self.nominativeOrAccusative(readings), clause.count < KeyboardWord.clauseLength,
               startsClause(words, before: index) {
                if index > 0, Self.coordinators.contains(words[index - 1]) { return nil }
                return .nounSubject(number: tag.number, gender: tag.number == "sg" ? tag.gender : "")
            }
        }
        return nil
    }

    /// Whether a preposition governs the word: it stands right after one, or after adjectives that do.
    /// Чи керує словом прийменник: той стоїть просто перед ним або перед прикметниками, що його супроводжують.
    private func isGoverned(_ words: [String], at index: Int) -> Bool {
        var position = index - 1
        while position >= 0, Self.isAdjectiveOnly(analyse(words[position])) { position -= 1 }
        return position >= 0 && government[words[position]] != nil
    }

    /// Nothing before the word is a verb, a preposition, a conjunction or a noun that could itself be the
    /// subject, and at most three words precede it.
    /// Перед словом немає дієслова, прийменника, сполучника чи іменника, який сам міг би бути підметом,
    /// і слів перед ним не більше трьох.
    private func startsClause(_ words: [String], before index: Int) -> Bool {
        index <= 3 && words[..<index].allSatisfy { word in
            if Self.coordinators.contains(word) || government[word] != nil { return false }
            if Self.readAsNounsByMistake.contains(word) { return true }
            let readings = analyse(word)
            return !Self.isFiniteVerb(readings)
                && !readings.contains { $0.tag.pos == "N" && $0.tag.grammaticalCase == "nom" }
        }
    }

    private static func isAdjectiveOnly(_ readings: [Reading]) -> Bool {
        !readings.isEmpty && readings.allSatisfy { $0.tag.pos == "A" }
    }

    /// The nominative reading of a noun whose readings are only nominative and accusative of one number
    /// and gender, with at least one nominative.
    /// Називний розбір іменника, усі розбори якого — лише називний і знахідний одного числа й роду.
    private static func nominativeOrAccusative(_ readings: [Reading]) -> Tag? {
        guard let first = readings.first(where: { $0.tag.grammaticalCase == "nom" })?.tag, first.pos == "N" else { return nil }
        let same = readings.allSatisfy {
            $0.tag.pos == "N" && ["nom", "acc"].contains($0.tag.grammaticalCase) && $0.tag.number == first.number
                && $0.tag.gender == first.gender
        }
        return same ? first : nil
    }

    private static func isFiniteVerb(_ readings: [Reading]) -> Bool {
        !readings.isEmpty && readings.allSatisfy { $0.tag.pos == "V" && !$0.tag.tense.isEmpty && $0.tag.tense != "inf" }
    }

    private static func unambiguousNominative(_ readings: [Reading]) -> Tag? {
        guard let first = readings.first?.tag, first.pos == "N", first.grammaticalCase == "nom" else { return nil }
        let same = readings.allSatisfy {
            $0.tag.pos == "N" && $0.tag.grammaticalCase == "nom" && $0.tag.number == first.number
                && $0.tag.gender == first.gender
        }
        return same ? first : nil
    }

    /// Forms of the word's lemmas that satisfy the constraint, for a word that does not.
    /// Форми лем слова, що задовольняють обмеження, — для слова, яке йому не відповідає.
    func fittingForms(of word: String, _ constraint: Constraint) -> [String] {
        let readings = analyse(word)
        guard !readings.isEmpty, verdict(constraint, for: word) < 0 else { return [] }
        var result: [String] = []
        for lemma in Set(readings.compactMap(\.lemma)) {
            for (form, tag) in forms(of: lemma) where Self.isRelevant(tag, to: constraint) && Self.fits(tag, constraint) {
                if !result.contains(form) { result.append(form) }
            }
        }
        return result
    }

    /// +1 when some reading fits, -1 when every reading is of the constrained kind and none fits,
    /// 0 when the word is unknown or ambiguous with an unconstrained reading.
    /// +1 — якщо якийсь розбір пасує; -1 — якщо всі розбори підлягають обмеженню й жоден не пасує;
    /// 0 — якщо слово невідоме або має розбір, якого обмеження не стосується.
    func verdict(_ constraint: Constraint, for word: String) -> Int {
        var readings = analyse(word)
        // The colloquial short infinitive (робить) shadows every third-person verb in -ть; beside a
        // subject pronoun it is not a reading worth protecting.
        // Розмовний короткий інфінітив (робить) збігається з формами 3-ї особи на -ть; поруч із
        // займенником-підметом це прочитання не варто захищати.
        if constraint.isSubject, readings.contains(where: { $0.tag.pos == "V" && $0.tag.tense != "inf" }) {
            readings.removeAll { $0.tag.pos == "V" && $0.tag.tense == "inf" }
        }
        guard !readings.isEmpty else { return 0 }
        let relevant = readings.filter { Self.isRelevant($0.tag, to: constraint) }
        guard !relevant.isEmpty else { return 0 }
        if relevant.contains(where: { Self.fits($0.tag, constraint) }) { return 1 }
        return relevant.count == readings.count ? -1 : 0
    }

    func boost(_ constraint: Constraint?, candidate: String) -> Int {
        guard let constraint else { return 0 }
        let value = verdict(constraint, for: candidate)
        // A verb that contradicts the subject pronoun (ти … робить) is wrong, not merely less likely:
        // its penalty must outweigh corpus context, which comes from news text, not chats.
        // Дієслово, що суперечить займеннику-підмету, — помилка, а не менш імовірний варіант.
        if case .subject = constraint {
            // Right after a subject pronoun the verb is the likeliest next word, so fitting verbs gain more.
            // Одразу після займенника-підмета найімовірніше дієслово, тож пасовні дієслова отримують більше.
            return value < 0 ? -Self.subjectMismatchPenalty : 2 * weight * value
        }
        return weight * value
    }

    /// Larger than the strongest context boost (4000), so a mismatching verb drops below fitting ones.
    /// Більший за найсильніший контекстний бонус (4000): невідповідне дієслово опускається нижче.
    static let subjectMismatchPenalty = 4_500

    private static func isRelevant(_ tag: Tag, to constraint: Constraint) -> Bool {
        switch constraint {
        case .governedCases: ["N", "A", "P"].contains(tag.pos) && !tag.grammaticalCase.isEmpty
        case .subject, .nounSubject: tag.pos == "V" && ["pres", "fut", "past"].contains(tag.tense)
        case .modifier: ["N", "A"].contains(tag.pos) && !tag.grammaticalCase.isEmpty
        case .counted: tag.pos == "N" && !tag.grammaticalCase.isEmpty
        case .infinitive: tag.pos == "V" && !tag.tense.isEmpty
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
        case .nounSubject(let number, let gender):
            if tag.tense == "past" {
                return tag.number == number && (number == "pl" || gender.isEmpty || tag.gender == gender)
            }
            return tag.person == "3" && tag.number == number
        case .counted(let cases, let number):
            return cases.contains(tag.grammaticalCase) && (number.isEmpty || tag.number == number)
        case .infinitive:
            return tag.tense == "inf"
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

}
