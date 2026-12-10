import Foundation

actor KeyboardCompletionLexicon {
    struct Match: Sendable {
        let known: Bool
        let completions: [String]
        let corrections: [String]
        var predictions: [String] = []
        var preferred: [String] = []
        var contextualCompletion: String?
        var competingCorrection: String?
        /// The unknown word read as two words without the missing space (можливонам → можливо нам).
        /// Невідоме слово, прочитане як два слова без пропущеного пробілу.
        var split: String?
        /// Where the split goes among fixes: 0 first, 1 after the best correction, otherwise last.
        /// Compounding languages write joined words on purpose, so there it follows the other fixes.
        /// Місце розділення серед виправлень: 0 — перше, 1 — після найкращого виправлення, інакше в кінці.
        var splitPosition = 0
        /// A clearly joined pair of common words also competes with completions for the second slot.
        /// Явно злиті вживані слова змагаються й з доповненнями за друге місце.
        var splitCompetes = false
        /// Other forms of a known word that fit the preceding word, offered when revisiting it.
        /// Інші форми відомого слова, що пасують до попереднього, — під час повернення до слова.
        var forms: [String] = []
        /// The revisited word contradicts the previous word (до магазині): its fitting forms lead the bar.
        /// Слово, до якого повернулися, суперечить попередньому: пасовні форми стають першими.
        var formsFirst = false
        var indexed = false

        func choices(for word: KeyboardWord, checkerWords: [String] = [], checkerMisspelled: Bool = false) -> [String] {
            if word.text.isEmpty { return Array(predictions.prefix(3)) }
            // Revisiting a word prioritizes fixes so completions cannot hide them in the two available slots.
            // При поверненні до слова виправлення мають перевагу, щоб доповнення не займали обидва місця.
            let revising = !word.canComplete || !word.addsSpace
            let split = split.map { [$0] } ?? []
            let ordered = revising || checkerMisspelled ? corrections + checkerWords : checkerWords + corrections
            let fixes = Array(ordered.prefix(splitPosition)) + split + ordered.dropFirst(splitPosition)
            // Reserve one revisiting slot for an explicit phrase match, and keep the other for a fix.
            // При редагуванні лишаємо одне місце явному фразовому збігу, а друге — виправленню.
            let contextual = contextualCompletion.map { [$0] } ?? []
            let typing: [String]
            if splitCompetes, let split = self.split, let first = completions.first {
                typing = [first, split] + completions + fixes
            } else if let competingCorrection, let first = completions.first {
                typing = [first, competingCorrection] + completions + fixes
            } else {
                typing = completions + fixes
            }
            let alternatives = preferred + (revising ? (formsFirst ? forms + contextual + fixes : contextual + fixes + forms)
                + completions : typing)
            // A bare prefix that is not a word yet, with plenty of continuations, is being typed: keeping
            // it literally is useless, so its slot shows a third completion.
            // Початок, що ще не є словом і має багато продовжень, набирається: залишати його як є
            // марно, тож його місце займає третє доповнення.
            if !revising, !checkerMisspelled, !known, self.split == nil, preferred.isEmpty, completions.count >= 3,
               competingCorrection == nil {
                return Array(word.options(alternatives).prefix(3))
            }
            return [word.text] + word.options(alternatives).prefix(2)
        }
    }
    struct Supplement: Sendable { let input: String; let output: String }
    private struct ContextWord: Codable { let word: String; let count: Int }
    private struct Overrides: Decodable {
        var replacements: [String: String]
        var contexts: [String: [String]]
        var phrases: [String: [String]]
        enum CodingKeys: String, CodingKey { case replacements, contexts, phrases }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            replacements = try container.decodeIfPresent([String: String].self, forKey: .replacements) ?? [:]
            contexts = try container.decodeIfPresent([String: [String]].self, forKey: .contexts) ?? [:]
            phrases = try container.decodeIfPresent([String: [String]].self, forKey: .phrases) ?? [:]
        }
    }
    private struct Vocabulary {
        let index: KeyboardLexiconIndex?
        let fallback: [String]
        let known: Set<String>
        let context: [String: [ContextWord]]
        let authoredContext: [String: [String]]
        let phrases: [String: [String]]
        let replacements: [String: String]
        let typoModel: KeyboardTypoModel
        let agreement: KeyboardAgreementModel?
        let morphology: KeyboardMorphology?
    }

    private var activeLayout: KeyboardLayout?
    private var active: Vocabulary?
    private var settings = KeyboardDictionarySettings()
    private var learned: KeyboardLearnedVocabulary?
    private var personalLayout: KeyboardLayout?
    private var supplementary: [Supplement] = []
    private var systemReplacements: [String: [String]] = [:]
    private var systemKeys: [String] = []
    private var systemWords: Set<String> = []
    private var localIndex: KeyboardLexiconIndex?
    private var localDisplay: [String: String] = [:]
    private var learnedIndex: KeyboardLexiconIndex?
    private var learnedDisplay: [String: String] = [:]
    private var manualEntries: [(key: String, output: String)] = []
    private var localLayout: KeyboardLayout?

    func prepare(_ layout: KeyboardLayout) async {
        _ = vocabulary(for: layout)
        settings = (try? DictationBridge.keyboardDictionarySettings()) ?? settings
        learned = await KeyboardLearningStore.shared.load(layout, settings: settings, refresh: true)
        personalLayout = layout
        rebuildLocalIndex(layout)
    }

    func setSupplementary(_ entries: [Supplement]) {
        supplementary = Array(entries.filter {
            !$0.input.isEmpty && $0.input.count <= 48 && !$0.output.isEmpty && $0.output.count <= 160
        }.prefix(2_000))
        // Dictionary entries (including capitalization) are words, not user-authored shortcuts.
        // Словникові записи, зокрема з великими літерами, є словами, а не власними скороченнями.
        let shortcuts = supplementary.filter { KeyboardWord.completionKey($0.input) != KeyboardWord.completionKey($0.output) }
        systemReplacements = Dictionary(grouping: shortcuts, by: { KeyboardWord.completionKey($0.input) })
            .mapValues { $0.map(\.output) }
        systemKeys = systemReplacements.keys.sorted()
        systemWords = Set(supplementary.map { KeyboardWord.completionKey($0.output) })
        localLayout = nil
    }

    func release() {
        active = nil
        activeLayout = nil
        learned = nil
        personalLayout = nil
        localIndex = nil
        localDisplay.removeAll()
        learnedIndex = nil
        learnedDisplay.removeAll()
        localLayout = nil
    }

    func match(for word: KeyboardWord, layout: KeyboardLayout) async -> Match {
        guard !Task.isCancelled else { return Match(known: false, completions: [], corrections: []) }
        let vocabulary = vocabulary(for: layout)
        if personalLayout != layout {
            settings = (try? DictationBridge.keyboardDictionarySettings()) ?? settings
            learned = await KeyboardLearningStore.shared.load(layout, settings: settings)
            personalLayout = layout
        }
        guard !Task.isCancelled else { return Match(known: false, completions: [], corrections: []) }
        if localLayout != layout { rebuildLocalIndex(layout) }
        let personal = settings.learningEnabled && learned?.generation == settings.generation ? learned : nil
        let prefix = word.completionPrefix
        let manual = manualEntries
        let context = word.previous.map { previous in
            Dictionary((vocabulary.context[previous] ?? []).map { ($0.word, $0.count) }, uniquingKeysWith: max)
        } ?? [:]
        let selectedContext = word.previous.flatMap { personal?.contexts[$0] } ?? [:]
        let authoredContext = Set((vocabulary.authoredContext[word.previous ?? ""] ?? []).map(KeyboardWord.completionKey))
        let phraseKey = word.contextWords.count == 2 ? word.contextWords.joined(separator: " ") : nil
        let specificContext = phraseKey.flatMap { vocabulary.context[$0] } ?? []
        let phraseHints = phraseKey.flatMap { vocabulary.phrases[$0] }
            ?? (prefix.isEmpty ? nil : vocabulary.phrases[word.previous ?? ""]) ?? []
        var phraseWeights = Dictionary(specificContext.map {
            ($0.word, min(4_000, 2_500 + Int(log2(Double($0.count) + 1) * 250)))
        }, uniquingKeysWith: max)
        for (index, hint) in phraseHints.prefix(8).enumerated() {
            phraseWeights[KeyboardWord.completionKey(hint)] = max(1_200, 4_000 - index * 1_200)
        }
        // Grammar the previous word imposes (case, person, agreement); computed once per match.
        // Граматична вимога попереднього слова (відмінок, особа, узгодження); один раз на виклик.
        // Without a constraint from the previous word, the clause's subject pronoun still governs the verb.
        // Якщо попереднє слово нічого не вимагає, дієслово все одно узгоджується з підметом речення.
        let constraint = vocabulary.morphology.flatMap {
            $0.constraint(after: word.previous) ?? $0.subjectConstraint(in: word.clauseWords)
        }
        var rankCache: [String: Int] = [:]
        // A subject pronoun settles a verb's person and number; the previous word's ending statistics
        // (news text: «зараз триває») must not outvote it, so they only rank words grammar leaves open.
        // Підмет визначає особу й число дієслова; статистика закінчень після попереднього слова
        // (новинний текст) не може її переважити, тож діє лише там, де граматика нічого не каже.
        func grammar(_ key: String) -> Int {
            let syntax = vocabulary.morphology?.boost(constraint, candidate: key) ?? 0
            if case .subject = constraint, syntax != 0 { return syntax }
            return syntax + (vocabulary.agreement?.boost(after: word.previous, candidate: key) ?? 0)
        }
        func rank(_ candidate: KeyboardLexiconIndex.Candidate) -> Int {
            if let cached = rankCache[candidate.word] { return cached + candidate.frequency }
            let key = KeyboardWord.completionKey(candidate.word)
            let count = personal?.words[key]?.count ?? 0
            let boost = min(1_600, count * 180) + min(2_400, (selectedContext[key] ?? 0) * 350)
                + max(phraseWeights[key] ?? 0, authoredContext.contains(key) ? 4_500
                      : min(2_400, Int(log2(Double(max(0, context[key] ?? 0)) + 1) * 400)))
                + grammar(key)
            rankCache[candidate.word] = boost
            return candidate.frequency + boost
        }
        func ranksBefore(_ left: KeyboardLexiconIndex.Candidate, _ right: KeyboardLexiconIndex.Candidate) -> Bool {
            let a = rank(left), b = rank(right)
            return a == b ? left.word < right.word : a > b
        }
        if prefix.isEmpty {
            var candidates = (vocabulary.context[word.previous ?? ""] ?? []).map {
                KeyboardLexiconIndex.Candidate(word: $0.word, frequency: min(60, max(0, $0.count)) * 100)
            }
            candidates += selectedContext.keys.map { .init(word: personal?.words[$0]?.display ?? $0, frequency: 4_000) }
            if candidates.isEmpty { candidates = vocabulary.index?.completions(for: "", limit: 8) ?? [] }
            // Show a specific two-word continuation in the first slot and retain the broader alternatives.
            // Першою показуємо підказку за двома словами, поруч залишаємо загальні варіанти.
            let ranked = candidates.sorted(by: ranksBefore).map(\.word)
            let nearTies = specificContext.prefix { $0.count * 5 >= (specificContext.first?.count ?? 0) * 4 }
            let mostSpecific = phraseHints.first
                ?? ranked.first { candidate in nearTies.contains { $0.word == candidate } }
                ?? specificContext.first?.word
            let learnedChoices = ranked.filter { selectedContext[$0] != nil }
            let preferred = ranked.filter { authoredContext.contains($0) }
            let predictions = learnedChoices + [mostSpecific].compactMap { $0 } + preferred + ranked + specificContext.map(\.word)
            return Match(known: false, completions: [], corrections: [], predictions: word.options(predictions), indexed: vocabulary.index != nil)
        }
        let protected = manual.contains { $0.key == prefix && KeyboardWord.completionKey($0.output) == prefix }
            || systemWords.contains(prefix)
            || (personal?.words[prefix]?.count ?? 0) >= 2
        let known = protected || learnedIndex?.contains(prefix) == true || localIndex?.contains(prefix) == true
            || (vocabulary.index?.contains(prefix) ?? vocabulary.known.contains(prefix))
        // Grammar can only promote words it sees: with a constraint, look deeper than the 16 most frequent
        // (ми пої → поїдемо sits below поїзд, поїздки, поїхав…).
        // Граматика підносить лише слова, які бачить: з обмеженням беремо більше за 16 найчастіших.
        var candidates = vocabulary.index?.completions(for: prefix, limit: constraint == nil ? 16 : 48) ?? []
        // Retrieve contextual words before the global shortlist can discard them.
        // Додаємо контекстні слова до того, як загальний короткий список зможе їх відкинути.
        let contextual = Set(context.keys).union(phraseWeights.keys).sorted().compactMap {
            vocabulary.index?.candidate(for: $0)
        }
        candidates += contextual.filter { $0.word.unicodeScalars.starts(with: prefix.unicodeScalars) }
        if vocabulary.index == nil {
            candidates = vocabulary.fallback.enumerated().filter { $0.element.unicodeScalars.starts(with: prefix.unicodeScalars) }
                .prefix(16).map { .init(word: $0.element, frequency: 6_000 - $0.offset) }
        }
        candidates += (learnedIndex?.completions(for: prefix, limit: 16) ?? []).map {
            .init(word: learnedDisplay[$0.word] ?? $0.word, frequency: 5_000)
        }
        candidates += (localIndex?.completions(for: prefix, limit: 16) ?? []).map {
            .init(word: localDisplay[$0.word] ?? $0.word, frequency: $0.frequency)
        }
        // Keep the at-most-four context matches even when their global rank misses the index limit.
        // Зберігаємо до чотирьох контекстних слів, навіть якщо загальний рейтинг не включив їх до межі пошуку.
        for key in selectedContext.keys where key.unicodeScalars.starts(with: prefix.unicodeScalars) {
            if let entry = personal?.words[key], entry.count >= 2 {
                candidates.append(.init(word: entry.display, frequency: 5_000))
            }
        }
        // A leading word in the wrong form (ви … зробив) brings its fitting forms (зробили) at nearly its own
        // frequency: the lemma is what the context predicts, grammar picks the form.
        // Провідне слово в невідповідній формі приводить свої пасовні форми майже з власною частотою:
        // контекст передбачає лему, а форму обирає граматика.
        if let constraint, let morphology = vocabulary.morphology, let index = vocabulary.index {
            for leading in candidates.sorted(by: ranksBefore).prefix(8) {
                for form in morphology.fittingForms(of: leading.word, constraint)
                where form != leading.word && form.unicodeScalars.starts(with: prefix.unicodeScalars) {
                    guard let shipped = index.candidate(for: form), shipped.word == form else { continue }
                    candidates.append(.init(word: form, frequency: max(shipped.frequency, leading.frequency - Self.inheritedFormPenalty)))
                }
            }
        }
        let rankedCompletions = candidates.sorted(by: ranksBefore)
        let completions = word.completions(rankedCompletions.map(\.word)).map {
            let key = KeyboardWord.completionKey($0)
            return word.matchingCase(localDisplay[key] ?? learnedDisplay[key] ?? $0)
        }
        var explicit = manual.filter { $0.key == prefix }.map(\.output)
        if let replacement = vocabulary.replacements[prefix] { explicit.append(word.matchingCase(replacement)) }
        explicit += (systemReplacements[prefix] ?? []).filter { $0 != word.text }
        let manualCompletions = manual.filter { $0.key.unicodeScalars.starts(with: prefix.unicodeScalars) && $0.key != prefix }.map(\.output)
        let systemCompletions = systemKeys.lazy.filter { $0.unicodeScalars.starts(with: prefix.unicodeScalars) && $0 != prefix }.prefix(6)
            .flatMap { self.systemReplacements[$0] ?? [] }
        let corrected: [String]
        var competingCorrection: String?
        var bestCorrection: KeyboardLexiconIndex.Candidate?
        if known || word.endsInJoiner { corrected = [] }
        else if let index = vocabulary.index {
            let local = (localIndex?.corrections(for: prefix, limit: 8) ?? [])
                + (learnedIndex?.corrections(for: prefix, limit: 8) ?? [])
            let contextFixes = contextual.compactMap { candidate -> KeyboardLexiconIndex.Candidate? in
                guard let distance = word.correctionDistance(to: candidate.word), distance > 0 else { return nil }
                var value = candidate; value.distance = distance
                return value
            }
            var scores: [String: Int] = [:]
            let correctionCandidates = local + index.corrections(for: prefix, limit: 24) + contextFixes
            for candidate in correctionCandidates {
                scores[candidate.word] = max(scores[candidate.word] ?? 0,
                    rank(candidate) + vocabulary.typoModel.bonus(for: prefix, candidate: candidate.word))
            }
            // A word the preceding words predict competes one edit closer: «wellness cneer» is «center»
            // (two edits, expected after «wellness») before «cheer» (one edit, not expected). It pays
            // `predictedCorrectionPenalty` rank points for it, so a one-edit word that is nearly as likely
            // keeps its place (measured on unseen text, see plans/keyboard-small-models.md: without the
            // penalty one-mistake typos lost 1.3 points of first places). Only the order changes; the
            // distance itself stays what it is for every other rule below.
            // Слово, яке передбачають попередні слова, конкурує на одну правку ближче: «wellness cneer» —
            // це «center» (дві правки, очікуване після «wellness»), а не «cheer» (одна правка, неочікуване).
            // За це воно віддає `predictedCorrectionPenalty` пунктів рейтингу, тож слово з однією правкою,
            // майже таке саме ймовірне, лишається на місці. Змінюється лише порядок; відстань для всіх
            // інших правил нижче лишається справжньою.
            let predicted = Set(contextual.map(\.word))
            // A shorter word is not lifted: the frequent short words (the, to, car) follow almost any word.
            // Коротше слово не піднімаємо: часті короткі слова (the, to, car) стоять майже після будь-якого.
            let typedLength = prefix.unicodeScalars.count
            func lifted(_ candidate: KeyboardLexiconIndex.Candidate) -> Bool {
                candidate.distance > 1 && predicted.contains(candidate.word)
                    && candidate.word.unicodeScalars.count >= typedLength
            }
            func orderingDistance(_ candidate: KeyboardLexiconIndex.Candidate) -> Int {
                lifted(candidate) ? candidate.distance - 1 : candidate.distance
            }
            func orderingScore(_ candidate: KeyboardLexiconIndex.Candidate) -> Int {
                (scores[candidate.word] ?? 0) - (lifted(candidate) ? Self.predictedCorrectionPenalty : 0)
            }
            let rankedCorrections = correctionCandidates.sorted {
                if orderingDistance($0) != orderingDistance($1) { return orderingDistance($0) < orderingDistance($1) }
                let a = orderingScore($0), b = orderingScore($1)
                return a == b ? $0.word < $1.word : a > b
            }
            bestCorrection = rankedCorrections.first
            corrected = rankedCorrections.map { word.matchingCase(localDisplay[$0.word] ?? learnedDisplay[$0.word] ?? $0.word) }
            // Keep the leading completion. Offer a one-edit fix only if it outranks all continuations
            // of the typed prefix together by a full Zipf unit: «заг» has many rarer words that are
            // jointly far likelier than a typo for «за».
            // Зберігаємо перше доповнення; близьке виправлення показуємо, лише якщо воно на цілу одиницю
            // Zipf переважає всі продовження набраного початку разом: слова на «заг» разом імовірніші
            // за одруківку в «за».
            if completions.count >= 2, prefix.unicodeScalars.count >= 3, explicit.isEmpty, manualCompletions.isEmpty,
               systemCompletions.isEmpty, let fix = rankedCorrections.first, fix.distance == 1,
               !fix.word.unicodeScalars.starts(with: prefix.unicodeScalars),
               // Cutting the typed letters back to a short function word (заг → за) is no fix while letters
               // are still being added; longer words keep their trailing-letter fixes (thinkk → think).
               // Обрізати набране до короткого службового слова (заг → за) — не виправлення, поки літери
               // додаються; довші слова зберігають виправлення зайвої літери в кінці.
               !(word.canComplete && fix.word.unicodeScalars.count <= 3
                 && prefix.unicodeScalars.starts(with: fix.word.unicodeScalars)),
               let completionMass = Self.combinedRank(rankedCompletions.map(rank)),
               rank(fix) + vocabulary.typoModel.bonus(for: prefix, candidate: fix.word)
                >= completionMass + Self.correctionMargin {
                competingCorrection = corrected.first
            }
        } else {
            let local = ((localIndex?.corrections(for: prefix, limit: 8) ?? [])
                + (learnedIndex?.corrections(for: prefix, limit: 8) ?? [])).map {
                word.matchingCase(localDisplay[$0.word] ?? learnedDisplay[$0.word] ?? $0.word)
            }
            corrected = word.options(local + word.nearby(in: vocabulary.fallback.map(Array.init)))
        }
        let allCompletions = manualCompletions + Array(systemCompletions) + completions
        let split = known || !explicit.isEmpty ? nil
            : vocabulary.index.flatMap { splitWord(word, index: $0, vocabulary: vocabulary, layout: layout) }
        // With completions on offer only a strong pair (or a case/script boundary) is shown, beside the
        // leading completion. Without them the split leads the fixes unless a one-letter correction of the
        // whole word is clearly more frequent than the weaker half (hais → has, not «ha is»).
        // Коли є доповнення, показуємо лише сильну пару поруч із першим доповненням. Без них розділення
        // йде першим, якщо виправлення однієї літери не значно частіше за слабшу половину.
        let splitCompetes = split.map { candidate in
            candidate.score >= 4_000 && !allCompletions.isEmpty
                && (bestCorrection.map { $0.distance > 1 || rank($0) <= candidate.score } ?? true)
        } ?? false
        let usableSplit = split.flatMap { allCompletions.isEmpty || splitCompetes ? $0 : nil }
        var splitPosition = 0
        if [.german, .dutch, .swedish].contains(layout) { splitPosition = Int.max }
        else if let usableSplit, let fix = bestCorrection, fix.distance == 1, rank(fix) > usableSplit.score + 300 {
            splitPosition = 1
        }
        let revising = !word.canComplete || !word.addsSpace
        var forms: [String] = []
        var formsFirst = false
        if known && revising, let index = vocabulary.index {
            if let morphology = vocabulary.morphology, let constraint,
               let grammatical = grammaticalForms(of: word, index: index, morphology: morphology,
                                                  constraint: constraint, rank: rank) {
                forms = grammatical
                formsFirst = !grammatical.isEmpty && morphology.verdict(constraint, for: prefix) < 0
            } else {
                forms = otherForms(of: word, index: index, vocabulary: vocabulary, rank: rank)
            }
        }
        return Match(known: known, completions: word.options(allCompletions),
                     corrections: word.options(explicit + corrected), preferred: word.options(explicit),
                     contextualCompletion: completions.first { phraseWeights[KeyboardWord.completionKey($0)] != nil },
                     competingCorrection: competingCorrection, split: usableSplit?.text,
                     splitPosition: splitPosition, splitCompetes: splitCompetes, forms: word.options(forms),
                     formsFirst: formsFirst,
                     indexed: vocabulary.index != nil)
    }

    /// How much a one-edit fix of an unknown word may trail the leading completion and still take the
    /// second slot (сеа → села beside сеанс). Held-out typing (KeyboardTypingEvaluationTests): smaller
    /// margins add no fixes but cost keystroke savings (uk 34.4% at 1000, 33.7% at 0).
    /// Наскільки виправлення однієї літери може поступатися першому доповненню й усе ж посісти друге місце.
    static let correctionMargin = 1_000

    /// What a two-edit word, lifted to one edit because the preceding words predict it, pays in rank points.
    /// Chosen on the dev half of unseen news (uk, en): 3,500 keeps one-mistake first places within 0.4 points
    /// while two-mistake first places gain 3.5 (uk) and 5.5 (en); 0 gains 4.5 / 6.4 but loses 1.2 / 1.8.
    /// Скільки пунктів рейтингу віддає слово з двома правками, підняте на одну, бо його передбачають попередні слова.
    /// Обрано на половині «dev» незнайомих новин (uk, en): 3 500 тримає перші місця однопомилкових у межах 0,4 п.,
    /// а двопомилкових додає 3,5 (uk) і 5,5 (en); за 0 було б 4,5 / 6,4, але втрата 1,2 / 1,8.
    static let predictedCorrectionPenalty = 3_500

    /// How far below its leading sibling an inherited fitting form starts, before grammar boosts.
    /// На скільки нижче за провідну форму стартує успадкована пасовна форма до граматичних бонусів.
    static let inheritedFormPenalty = 300

    /// Ranks are 1000 × log10 of a weight; the rank of the weights added together.
    /// Рейтинги — це 1000 × log10 ваги; повертає рейтинг суми цих ваг.
    static func combinedRank(_ ranks: [Int]) -> Int? {
        guard let top = ranks.max() else { return nil }
        let sum = ranks.reduce(0.0) { $0 + pow(10, Double($1 - top) / 1_000) }
        return top + Int((log10(sum) * 1_000).rounded())
    }

    /// One-letter words that may stand on either side of a missing space, per language.
    /// Однолітерні слова, які можуть стояти з будь-якого боку пропущеного пробілу.
    private static let singleLetterWords: [KeyboardLayout: Set<String>] = [
        .ukrainian: ["і", "й", "в", "у", "з", "а", "о", "я"], .russian: ["и", "в", "у", "с", "к", "а", "о", "я"],
        .polish: ["i", "w", "z", "a", "o", "u"], .czech: ["a", "i", "k", "o", "s", "u", "v", "z"],
        .english: ["a", "i"], .spanish: ["a", "o", "y", "e", "u"], .french: ["a", "à", "y"],
        .italian: ["a", "e", "o", "i"], .portuguese: ["a", "e", "o"], .swedish: ["i", "å"],
    ]

    /// Reads an unknown word as two dictionary words joined by a missed space. Both halves must be
    /// common; context and a caret resting exactly between them make the reading more likely.
    /// Читає невідоме слово як два словникові слова без пробілу. Обидві частини мають бути вживаними;
    /// контекст і курсор саме між ними підвищують імовірність такого прочитання.
    private func splitWord(_ word: KeyboardWord, index: KeyboardLexiconIndex, vocabulary: Vocabulary,
                           layout: KeyboardLayout) -> (text: String, score: Int)? {
        let letters = Array(word.completionPrefix.unicodeScalars)
        guard (3...40).contains(letters.count), word.text.allSatisfy(\.isLetter) else { return nil }
        let singles = Self.singleLetterWords[layout] ?? []
        func lookup(_ scalars: ArraySlice<Unicode.Scalar>) -> KeyboardLexiconIndex.Candidate? {
            var view = String.UnicodeScalarView(); view.append(contentsOf: scalars)
            let text = String(view)
            guard let candidate = index.candidate(for: text), candidate.word == text else { return nil }
            return candidate
        }
        // A lowercase letter followed by a capital, or a change of script, inside one word is almost
        // always a missed space (дляNintendo, пунктамиНародичі, newsпоказало). Original spelling is kept.
        // Мала літера перед великою або зміна письма всередині слова майже завжди означають пропущений
        // пробіл. Написання обох частин зберігаємо.
        let original = Array(word.text)
        if original.count == letters.count {
            for cut in 2..<max(2, original.count - 1) {
                let left = original[cut - 1], right = original[cut]
                let cased = left.isLowercase && right.isUppercase
                let scripts = Self.isLatin(left) != Self.isLatin(right)
                guard cased || scripts else { continue }
                let known = [lookup(letters[..<cut]), lookup(letters[cut...])].compactMap { $0 }
                guard known.contains(where: { $0.frequency >= 3_000 }) || scripts && !known.isEmpty else { continue }
                return (String(original[..<cut]) + " " + String(original[cut...]), 9_000)
            }
        }
        // Each half must be a common word; short halves must be very common, single letters listed.
        // Кожна частина — вживане слово; короткі — дуже вживані, однолітерні — лише зі списку.
        func part(_ scalars: ArraySlice<Unicode.Scalar>) -> KeyboardLexiconIndex.Candidate? {
            var view = String.UnicodeScalarView(); view.append(contentsOf: scalars)
            // A trailing single letter is a doubled key far more often than a missed space (безопасноо).
            // Одна літера в кінці частіше є подвоєним натисканням, ніж пропущеним пробілом.
            if scalars.count == 1 && (!singles.contains(String(view)) || scalars.endIndex == letters.endIndex) { return nil }
            guard let candidate = lookup(scalars) else { return nil }
            let floor = scalars.count == 1 ? 0 : scalars.count == 2 ? 5_000 : scalars.count == 3 ? 3_000 : 2_400
            return candidate.frequency >= floor ? candidate : nil
        }
        let caret = word.text.unicodeScalars.count - word.trailing.unicodeScalars.count
        var best: (score: Int, left: String, right: String)?
        for cut in 1..<letters.count {
            guard let left = part(letters[..<cut]), let right = part(letters[cut...]) else { continue }
            // Ukrainian second person plural is the third person singular plus «те» (зливає + те =
            // зливаєте): a rare verb form, not a missed space.
            // Українська 2-га особа множини — це 3-тя особа однини + «те»: рідкісна форма, а не пропущений пробіл.
            if layout == .ukrainian, right.word == "те", left.word.hasSuffix("є") || left.word.hasSuffix("е") { continue }
            var score = min(left.frequency, right.frequency)
            if let previous = word.previous, vocabulary.context[previous]?.contains(where: { $0.word == left.word }) == true {
                score += 800
            }
            if vocabulary.context[left.word]?.contains(where: { $0.word == right.word }) == true { score += 1_200 }
            if !word.trailing.isEmpty && cut == caret { score += 3_000 }
            if best.map({ score > $0.score }) ?? true { best = (score, left.word, right.word) }
        }
        return best.map { (word.matchingCase($0.left + " " + $0.right), $0.score) }
    }

    private static func isLatin(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { $0.value < 0x0250 } ?? false
    }

    /// Other forms of the revisited word's lemmas, those that fit the previous word first (до магазин
    /// → магазину, ти знаю → знаєш). Nil when the word is not in the morphology, so the statistical
    /// fallback runs.
    /// Інші форми лем слова, до якого повернулися; спершу ті, що пасують до попереднього слова.
    /// Nil, якщо слова немає в морфології: тоді працює статистичний запасний варіант.
    private func grammaticalForms(of word: KeyboardWord, index: KeyboardLexiconIndex, morphology: KeyboardMorphology,
                                  constraint: KeyboardMorphology.Constraint,
                                  rank: (KeyboardLexiconIndex.Candidate) -> Int) -> [String]? {
        let key = KeyboardMorphology.key(word.completionPrefix)
        let lemmas = Set(morphology.analyse(key).compactMap(\.lemma))
        guard !lemmas.isEmpty else { return nil }
        var seen = Set<String>([key])
        var fitting: [KeyboardLexiconIndex.Candidate] = []
        var others: [KeyboardLexiconIndex.Candidate] = []
        for lemma in lemmas {
            for (form, _) in morphology.forms(of: lemma) where seen.insert(form).inserted {
                guard let candidate = index.candidate(for: form), candidate.word == form else { continue }
                if morphology.verdict(constraint, for: form) > 0 { fitting.append(candidate) } else { others.append(candidate) }
            }
        }
        let chosen = (fitting.isEmpty ? others : fitting)
            .sorted { rank($0) == rank($1) ? $0.word < $1.word : rank($0) > rank($1) }
        return chosen.prefix(2).map { word.matchingCase($0.word) }
    }

    /// Forms of the same word (shared stem, different ending) ranked by how well they follow the
    /// preceding word. Only offered when the user returns to a word, never while typing it.
    /// Форми того самого слова (спільна основа, інше закінчення), упорядковані за узгодженням
    /// з попереднім словом. Пропонуються лише під час повернення до слова, не під час набору.
    private func otherForms(of word: KeyboardWord, index: KeyboardLexiconIndex, vocabulary: Vocabulary,
                            rank: (KeyboardLexiconIndex.Candidate) -> Int) -> [String] {
        guard let agreement = vocabulary.agreement, let previous = word.previous,
              agreement.score(after: previous, candidate: word.completionPrefix) != nil else { return [] }
        let key = word.completionPrefix
        let letters = Array(key.unicodeScalars)
        guard letters.count >= 4 else { return [] }
        // Endings are one or two letters; a four-letter word keeps a three-letter stem (знаю → зна).
        // Закінчення має одну-дві літери; у слові з чотирьох літер основа — три (знаю → зна).
        var view = String.UnicodeScalarView(); view.append(contentsOf: letters.dropLast(min(2, letters.count - 3)))
        let stem = String(view)
        guard stem.unicodeScalars.count >= 3 else { return [] }
        let siblings = index.completions(for: stem, limit: 24).filter {
            $0.word != key && $0.frequency >= 2_500 && abs($0.word.unicodeScalars.count - letters.count) <= 3
        }
        let current = index.candidate(for: key).map(rank) ?? 0
        return siblings.sorted { rank($0) == rank($1) ? $0.word < $1.word : rank($0) > rank($1) }
            .filter { rank($0) > current - 1_000 }
            .prefix(2).map { word.matchingCase($0.word) }
    }

    func recordChoice(_ choice: String, after previous: String?, layout: KeyboardLayout) async {
        guard settings.learningEnabled else { return }
        let value = await KeyboardLearningStore.shared.record(choice, after: previous, layout: layout, settings: settings)
        if personalLayout == layout { learned = value; rebuildLearnedIndex() }
    }

    private func rebuildLocalIndex(_ layout: KeyboardLayout) {
        manualEntries = settings.entries.filter { $0.layout == layout }.map { ($0.key, $0.output) }
        var words: [String: Int] = [:]
        var display: [String: String] = [:]
        func add(_ text: String, score: Int) {
            guard (1...40).contains(text.count),
                  KeyboardWord(before: text, after: "", selection: nil)?.text == text else { return }
            let key = KeyboardWord.completionKey(text)
            if score > words[key, default: -1] { words[key] = score; display[key] = text }
        }
        for entry in supplementary { add(entry.output, score: 5_500) }
        for entry in settings.entries where entry.layout == layout { add(entry.output, score: 7_000) }
        localIndex = KeyboardLexiconIndex.personal(words)
        localDisplay = display
        localLayout = layout
        rebuildLearnedIndex()
    }

    private func rebuildLearnedIndex() {
        guard settings.learningEnabled, let learned, learned.generation == settings.generation else {
            learnedIndex = nil
            learnedDisplay.removeAll()
            return
        }
        // Selection changes only this small overlay, never the stable supplementary/manual index.
        // Вибір підказки оновлює лише малий шар навчання, без перебудови системних і ручних слів.
        let accepted = learned.words.filter { $0.value.count >= 2 }
        learnedIndex = KeyboardLexiconIndex.personal(accepted.mapValues { 5_000 + min(1_600, $0.count * 180) })
        learnedDisplay = accepted.mapValues(\.display)
    }

    private func vocabulary(for layout: KeyboardLayout) -> Vocabulary {
        if activeLayout == layout, let active { return active }
        let index = KeyboardLexiconIndex.bundledURL(for: layout).flatMap { try? KeyboardLexiconIndex(url: $0) }
        let fallback: [String]
        if index == nil {
            let text = layout.resourceURL("completion-\(layout.rawValue)", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            fallback = text.split(whereSeparator: \.isNewline).map { KeyboardWord.completionKey(String($0)) }
        } else { fallback = [] }
        let context = layout.resourceURL("context-\(layout.rawValue)", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: [ContextWord]].self, from: $0) } ?? [:]
        let overrides = layout.resourceURL("overrides", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: Overrides].self, from: $0) }?[layout.rawValue]
        var combined = context
        for (previous, next) in overrides?.contexts ?? [:] {
            let key = KeyboardWord.completionKey(previous)
            let authored = Set(next.map(KeyboardWord.completionKey))
            let other = (context[key] ?? []).filter { !authored.contains($0.word) }
            combined[key] = next.enumerated().map {
                ContextWord(word: $0.element, count: max(2, 20 - $0.offset))
            } + other
        }
        let value = Vocabulary(index: index, fallback: fallback, known: Set(fallback), context: combined,
                               authoredContext: overrides?.contexts ?? [:],
                               phrases: overrides?.phrases ?? [:],
                               replacements: overrides?.replacements ?? [:], typoModel: KeyboardTypoModel(layout: layout),
                               agreement: KeyboardAgreementModel.bundled(for: layout),
                               morphology: KeyboardMorphology.bundled(for: layout))
        active = value
        activeLayout = layout
        return value
    }


}

/// Separate extension-only learning writer; the app owns settings and reset generations.
/// Навчання записує лише клавіатура; застосунок керує налаштуваннями й поколіннями скидання.
actor KeyboardLearningStore {
    static let shared = KeyboardLearningStore()
    private var cache: [KeyboardLayout: KeyboardLearnedVocabulary] = [:]

    func load(_ layout: KeyboardLayout, settings: KeyboardDictionarySettings, refresh: Bool = false) -> KeyboardLearnedVocabulary {
        if !refresh, let value = cache[layout], value.generation == settings.generation { return value }
        let value = (try? DictationBridge.keyboardLearning(layout, generation: settings.generation))
            ?? KeyboardLearnedVocabulary(generation: settings.generation)
        cache[layout] = value
        return value
    }

    func record(_ text: String, after previous: String?, layout: KeyboardLayout,
                settings: KeyboardDictionarySettings) -> KeyboardLearnedVocabulary {
        var value = load(layout, settings: settings)
        guard settings.learningEnabled else { return value }
        value.record(text, after: previous)
        cache[layout] = value
        try? DictationBridge.setKeyboardLearning(value, layout: layout)
        return value
    }
}
