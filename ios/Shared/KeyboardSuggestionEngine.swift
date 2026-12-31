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
        /// After a space: the word just finished as typed, and its best fix (пртваюоиво → привабливо).
        /// Після пробілу: щойно завершене слово, як його набрано, і найкраще виправлення.
        var finishedWord: String?
        var finishedFix: String?
        /// The best whole-word fix of an unknown word with what its confidence rests on.
        /// Найкраще виправлення невідомого слова цілим словом і те, на чому тримається впевненість.
        struct Confident: Sendable {
            let word: String
            /// Lead over the next best whole-word fix, in rank points (1000 = ten times likelier).
            let margin: Int
            /// Mistakes it assumes, by `KeyboardTypoModel.cost`.
            let cost: Double
            /// How likely the word is here: frequency plus context and grammar.
            let rank: Int
        }
        var confident: Confident?
        /// `confident` only adds the holds the user skipped (моі → мої): nothing else it could be.
        /// `confident` лише додає пропущені утримання (моі → мої): іншим словом це бути не може.
        var addsHeldLetters = false
        /// The fix the keyboard may put in place of the typed word by itself when the word is finished
        /// (owner, 2026-12-30: correct automatically at 99% confidence). On unseen sentences with simulated
        /// slips these limits were right in 99.2–99.6% of the replacements (test half) and replaced about a
        /// fifth of one-slip words and a seventh of two-slip words; 1 of 7,059 correctly typed words was
        /// changed. A lead of 3,500 replaced a third of one-slip words but was right in 98.8%.
        /// Виправлення, яке клавіатура може сама поставити замість набраного, коли слово завершено.
        /// На незнайомих реченнях із модельованими одруківками ці межі дали 99,2–99,6% правильних замін і
        /// замінили близько п'ятої частини слів з однією помилкою; з 7 059 правильно набраних слів змінено 1.
        func autocorrection(for word: KeyboardWord) -> String? {
            guard let confident, !known, word.canComplete, !word.revising, word.text.count >= (addsHeldLetters ? 2 : 4),
                  confident.margin >= Self.confidentMargin, confident.cost <= Self.confidentCost,
                  confident.rank >= Self.confidentRank else { return nil }
            return confident.word
        }
        static let confidentMargin = 4_500
        static let confidentCost = 1.5
        static let confidentRank = 3_500

        func choices(for word: KeyboardWord, checkerWords: [String] = [], checkerMisspelled: Bool = false) -> [String] {
            if word.text.isEmpty { return Array(((finishedFix.map { [$0] } ?? []) + predictions).prefix(3)) }
            // Revisiting a word prioritizes fixes so completions cannot hide them in the two available slots.
            // При поверненні до слова виправлення мають перевагу, щоб доповнення не займали обидва місця.
            let revising = word.revising
            let split = split.map { [$0] } ?? []
            let ordered = revising || checkerMisspelled ? corrections + checkerWords : checkerWords + corrections
            let fixes = Array(ordered.prefix(splitPosition)) + split + ordered.dropFirst(splitPosition)
            // Reserve one revisiting slot for an explicit phrase match, and keep the other for a fix.
            // При редагуванні лишаємо одне місце явному фразовому збігу, а друге — виправленню.
            let contextual = contextualCompletion.map { [$0] } ?? []
            let typing: [String]
            if addsHeldLetters, let competingCorrection {
                // «моі» is «мої» before it is the beginning of anything longer. / «моі» — це насамперед «мої».
                typing = [competingCorrection] + completions + fixes
            } else if splitCompetes, let split = self.split, let first = completions.first {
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
    private typealias ContextWord = KeyboardContextTable.Entry
    private struct StoredContextWord: Decodable { let word: String; let count: Int }
    /// The corpus table plus the few keys that authored hints rewrite.
    /// Таблиця корпусу та кілька ключів, які переписують авторські підказки.
    private struct Context {
        var corpus = KeyboardContextTable()
        var authored: [String: [ContextWord]] = [:]

        subscript(key: String) -> [ContextWord]? { authored[key] ?? corpus[key] }

        func count(after key: String, of following: String) -> Int? {
            if let entries = authored[key] { return entries.first { $0.word == following }?.count }
            return corpus.count(after: key, of: following)
        }
    }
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
        let context: Context
        let authoredContext: [String: [String]]
        let phrases: [String: [String]]
        let replacements: [String: String]
        let typoModel: KeyboardTypoModel
        let agreement: KeyboardAgreementModel?
        let morphology: KeyboardMorphology?
    }

    /// Dictionaries of the user's other languages in the same alphabet, for text that mixes them. Only the
    /// word lists: they are memory-mapped, so they add no memory of their own.
    /// Словники інших мов користувача тієї ж абетки — для тексту, що їх змішує. Лише списки слів: вони
    /// відображені з файлу, тож власної пам'яті не займають.
    private var companions: [KeyboardLexiconIndex] = []
    private var companionLayouts: [KeyboardLayout] = []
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

    func setCompanions(_ layouts: [KeyboardLayout]) {
        guard layouts != companionLayouts else { return }
        companionLayouts = layouts
        companions = layouts.compactMap { KeyboardLexiconIndex.bundledURL(for: $0).flatMap { try? KeyboardLexiconIndex(url: $0) } }
    }

    /// Below this a companion's word is too rare to be trusted over a likely typo.
    /// Нижче цієї частоти слово іншої мови надто рідкісне, щоб вірити йому, а не ймовірній одруківці.
    static let companionFloor = 2_300
    /// How much more a word must belong to one language to speak for it.
    /// Наскільки більше слово має належати одній мові, щоб свідчити за неї.
    static let languageLead = 700

    private func companionFrequency(_ key: String) -> Int {
        companions.compactMap { $0.candidate(for: key)?.frequency }.max() ?? 0
    }

    /// Positive when the last words of the clause are in another language of the user, negative when they are
    /// in the keyboard's own. / Додатне, коли останні слова речення іншою мовою, від'ємне — коли своєю.
    private func foreignLean(_ words: [String], own: KeyboardLexiconIndex?) -> Int {
        words.suffix(4).reduce(0) { sum, word in
            let foreign = companionFrequency(word), native = own?.candidate(for: word)?.frequency ?? 0
            return sum + (foreign > native + Self.languageLead ? 1 : native > foreign + Self.languageLead ? -1 : 0)
        }
    }

    /// Words for a swipe over the keys, most likely first: how well each explains the path, how common it is,
    /// and whether it fits after the previous word.
    /// Слова для свайпу клавішами, від найімовірнішого: як добре слово пояснює шлях, наскільки воно вживане
    /// і чи пасує після попереднього слова.
    func words(along path: KeyboardGlidePath, after previous: String?, clause: [String], layout: KeyboardLayout) -> [String] {
        let vocabulary = vocabulary(for: layout)
        if localLayout != layout { rebuildLocalIndex(layout) }
        let constraint = vocabulary.morphology.flatMap { $0.constraint(after: previous) ?? $0.subjectConstraint(in: clause) }
        var scores: [String: Int] = [:]
        let lean = companions.isEmpty ? 0 : foreignLean(clause, own: vocabulary.index)
        for (index, offset) in [(vocabulary.index, lean > 0 ? -800 : 0), (learnedIndex, 0), (localIndex, 0)]
            + companions.map({ (Optional($0), lean > 0 ? 0 : -1_500) }) {
            for (candidate, score) in index?.words(along: path) ?? [] {
                let context = previous.flatMap { vocabulary.context.count(after: $0, of: candidate.word) } ?? 0
                let value = score + offset + min(2_400, Int(log2(Double(max(0, context)) + 1) * 400))
                    + (vocabulary.morphology?.boost(constraint, candidate: candidate.word) ?? 0)
                let word = learnedDisplay[candidate.word] ?? localDisplay[candidate.word] ?? candidate.word
                scores[word] = max(scores[word] ?? .min, value)
            }
        }
        return scores.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(4).map(\.key)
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
        var constraint = vocabulary.morphology.flatMap { morphology in
            morphology.constraint(after: word.previous)
                ?? word.previousNumber.flatMap { morphology.constraint(afterNumber: $0) }
                ?? morphology.subjectConstraint(in: word.clauseWords)
        }
        // A clause that has just begun and has no subject of its own inherits the person and number of
        // the sentence before it. An inherited subject only favours the agreeing forms.
        // Речення, яке щойно почалося й не має власного підмета, успадковує особу й число попереднього.
        // Успадкований підмет лише надає перевагу узгодженим формам.
        var inherited = false
        if constraint == nil, word.clauseWords.count <= 1,
           let carried = vocabulary.morphology?.carriedSubject(in: word.earlierWords) {
            constraint = carried
            inherited = true
        }
        var rankCache: [String: Int] = [:]
        // A subject pronoun settles a verb's person and number; the previous word's ending statistics
        // (news text: «зараз триває») must not outvote it, so they only rank words grammar leaves open.
        // Підмет визначає особу й число дієслова; статистика закінчень після попереднього слова
        // (новинний текст) не може її переважити, тож діє лише там, де граматика нічого не каже.
        func grammar(_ key: String) -> Int {
            let syntax = vocabulary.morphology?.boost(constraint, candidate: key) ?? 0
            if inherited {
                return (syntax > 0 ? Self.inheritedSubjectBoost : 0)
                    + (vocabulary.agreement?.boost(after: word.previous, candidate: key) ?? 0)
            }
            if case .subject = constraint, syntax != 0 { return syntax }
            return syntax + (vocabulary.agreement?.boost(after: word.previous, candidate: key) ?? 0)
        }
        // A word typed or fixed inside a sentence must also lead to the word after it: how often that word
        // follows the candidate, and whether it fits the grammar the candidate would impose on it.
        // Слово, яке набирають чи виправляють усередині речення, має ще й вести до наступного: як часто
        // воно йде після кандидата і чи пасує до граматики, якої кандидат від нього вимагає.
        let following = word.following
        func leadsOn(_ key: String) -> Int {
            guard let following else { return 0 }
            var boost = 0
            if let count = vocabulary.context.count(after: key, of: following) {
                boost += min(Self.followingWordBoost, Int(log2(Double(max(0, count)) + 1) * 400))
            }
            if let morphology = vocabulary.morphology, let imposed = morphology.constraint(after: key) {
                boost += max(-Self.followingWordBoost, min(1_200, morphology.boost(imposed, candidate: following)))
            }
            return boost
        }
        func rank(_ candidate: KeyboardLexiconIndex.Candidate) -> Int {
            if let cached = rankCache[candidate.word] { return cached + candidate.frequency }
            let key = KeyboardWord.completionKey(candidate.word)
            let count = personal?.words[key]?.count ?? 0
            let boost = min(1_600, count * 180) + min(2_400, (selectedContext[key] ?? 0) * 350)
                + max(phraseWeights[key] ?? 0, authoredContext.contains(key) ? 4_500
                      : min(2_400, Int(log2(Double(max(0, context[key] ?? 0)) + 1) * 400)))
                + grammar(key) + leadsOn(key)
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
            var result = Match(known: false, completions: [], corrections: [], predictions: word.options(predictions), indexed: vocabulary.index != nil)
            // The word before the space is read once more as a word the user came back to. Only a word the
            // packs do not know at all is offered a fix here: this slot otherwise belongs to the next word.
            // Слово перед пробілом ще раз читається як слово, до якого повернулися. Виправлення тут
            // пропонується лише слову, якого словники не знають зовсім: це місце належить наступному слову.
            if let text = word.finishedText, let finished = KeyboardWord(before: text, after: " ", selection: nil),
               finished.text.count >= 3 {
                let earlier = await match(for: finished, layout: layout)
                if !earlier.known, let fix = earlier.split == nil || earlier.splitPosition > 0 ? earlier.corrections.first : earlier.split {
                    result.finishedWord = finished.text
                    result.finishedFix = fix
                    result.predictions.removeAll { KeyboardWord.completionKey($0) == KeyboardWord.completionKey(fix) }
                }
            }
            return result
        }
        let protected = manual.contains { $0.key == prefix && KeyboardWord.completionKey($0.output) == prefix }
            || systemWords.contains(prefix)
            || (personal?.words[prefix]?.count ?? 0) >= 2
        // A word of the user's other language is a word, not a typo, unless the keyboard's own language has a
        // clear claim to the sentence and the word is rare.
        // Слово іншої мови користувача — це слово, а не одруківка, хіба що речення явно своєю мовою, а слово рідкісне.
        let lean = companions.isEmpty ? 0 : foreignLean(word.clauseWords, own: vocabulary.index)
        let foreignFloor = lean > 0 ? 1_000 : lean < 0 ? Self.companionFloor + 700 : Self.companionFloor
        let foreign = !companions.isEmpty && companionFrequency(prefix) >= foreignFloor
        let known = protected || foreign || learnedIndex?.contains(prefix) == true || localIndex?.contains(prefix) == true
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
        for companion in companions {
            candidates += companion.completions(for: prefix, limit: 8).compactMap { candidate in
                guard vocabulary.index?.contains(candidate.word) != true else { return nil }
                return .init(word: candidate.word, frequency: candidate.frequency + (lean > 0 ? 1_500 : -1_500))
            }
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
        // The best fix that reads the typed letters as a whole word, and its place among the fixes.
        // Найкраще виправлення, що читає набране як ціле слово, та його місце серед виправлень.
        var wholeFix: (place: Int, candidate: KeyboardLexiconIndex.Candidate)?
        var confidentFix: Match.Confident?
        // A word only the bundled pack knows may still be a slip of a far likelier one (у мена → у мене):
        // rare forms fill a large pack. Words the user added, learned or the system supplies are never doubted.
        // Слово, яке знає лише вбудований словник, може бути одруківкою значно ймовірнішого (у мена → у мене):
        // великий словник повний рідкісних форм. Слова користувача, вивчені й системні сумніву не підлягають.
        let doubtful = known && !protected && !foreign && learnedIndex?.contains(prefix) != true && localIndex?.contains(prefix) != true
        if word.endsInJoiner || (known && !doubtful) { corrected = [] }
        else if let index = vocabulary.index {
            let typed = Array(prefix)
            let typedLength = prefix.unicodeScalars.count
            let local = (localIndex?.corrections(for: prefix, limit: 8) ?? [])
                + (learnedIndex?.corrections(for: prefix, limit: 8) ?? [])
            let contextFixes = contextual.compactMap { candidate -> KeyboardLexiconIndex.Candidate? in
                guard let distance = word.correctionDistance(to: candidate.word), distance > 0,
                      !known || distance == 1 else { return nil }
                var value = candidate; value.distance = distance
                return value
            }
            var firstLetters = Set(typed.prefix(2).flatMap { $0.unicodeScalars.map(\.value) })
            if let first = typed.first {
                for letter in vocabulary.typoModel.near(first) { firstLetters.formUnion(letter.unicodeScalars.map(\.value)) }
            }
            let companionFixes = known || lean <= 0 ? [] : companions.flatMap {
                $0.corrections(for: prefix, limit: 8, maximumNodes: Self.correctionSearchNodes, firstLetters: firstLetters)
            }
            let bundled = companionFixes + index.corrections(
                for: prefix, limit: 32, maximumNodes: Self.correctionSearchNodes, tolerance: known ? 1 : nil,
                firstLetters: firstLetters,
                prefixTolerance: known || word.revising ? 0 : KeyboardWord.prefixTolerance(typedLength: typedLength))
            // One score for every fix: how likely the word is here, minus what its mistakes cost. A likely
            // word two slips away («зрлити» → «зробити») can outrank a rare one a single slip away («злити»).
            // Одна оцінка для кожного виправлення: наскільки слово тут імовірне мінус ціна його помилок.
            // Імовірне слово за дві помилки може випередити рідкісне за одну.
            var scores: [String: Int] = [:]
            var best: [String: KeyboardLexiconIndex.Candidate] = [:]
            for candidate in local + bundled + contextFixes {
                let cost = vocabulary.typoModel.cost(typed: typed, candidate: Array(KeyboardWord.completionKey(candidate.word)),
                                                     prefix: candidate.completes)
                let score = rank(candidate) - Int(cost * Double(Self.mistakePenalty))
                    - (candidate.completes ? Self.unfinishedFixPenalty : 0)
                if score > scores[candidate.word] ?? Int.min { scores[candidate.word] = score; best[candidate.word] = candidate }
            }
            var pool = Array(best.values)
            if known {
                let own = index.candidate(for: prefix).map(rank) ?? 0
                pool.removeAll { (scores[$0.word] ?? 0) < own + Self.knownWordMargin }
            }
            let rankedCorrections = pool.sorted {
                let a = scores[$0.word] ?? 0, b = scores[$1.word] ?? 0
                return a == b ? $0.word < $1.word : a > b
            }
            if !known {
                let whole = rankedCorrections.filter { !$0.completes }
                if let top = whole.first {
                    let next = whole.dropFirst().first.map { scores[$0.word] ?? 0 } ?? -10_000
                    confidentFix = .init(
                        word: word.matchingCase(localDisplay[top.word] ?? learnedDisplay[top.word] ?? top.word),
                        margin: (scores[top.word] ?? 0) - next,
                        cost: vocabulary.typoModel.cost(typed: typed, candidate: Array(KeyboardWord.completionKey(top.word))),
                        rank: rank(top))
                }
            }
            bestCorrection = rankedCorrections.first
            wholeFix = rankedCorrections.enumerated().first { !$0.element.completes }.map { ($0.offset, $0.element) }
            // What a fix weighs against the continuations of the typed letters: its own likelihood when it is
            // one plain slip away, less for every further mistake.
            // Вага виправлення проти продовжень набраного: власна ймовірність, якщо до нього одна звичайна
            // помилка, і менше за кожну наступну.
            func standing(_ fix: KeyboardLexiconIndex.Candidate) -> Int {
                min(rank(fix) + vocabulary.typoModel.bonus(for: prefix, candidate: fix.word),
                    (scores[fix.word] ?? 0) + Self.mistakePenalty)
            }
            corrected = rankedCorrections.map { word.matchingCase(localDisplay[$0.word] ?? learnedDisplay[$0.word] ?? $0.word) }
            // Keep the leading completion. Offer a fix beside it only if it outranks all continuations
            // of the typed prefix together by a full Zipf unit after paying for all but one of its mistakes:
            // «заг» has many rarer words that are jointly far likelier than a typo for «за».
            // Зберігаємо перше доповнення; виправлення показуємо поруч, лише якщо воно на цілу одиницю
            // Zipf переважає всі продовження набраного початку разом, заплативши за всі помилки, крім однієї.
            // A known word with continuations is most often the beginning of a longer one while it is typed.
            // Відоме слово з продовженнями під час набору найчастіше є початком довшого.
            if known {
                if word.revising || completions.count < 2 { competingCorrection = corrected.first }
                else if let fix = rankedCorrections.first, let mass = Self.combinedRank(rankedCompletions.map(rank)),
                        standing(fix) >= mass + Self.correctionMargin {
                    competingCorrection = word.matchingCase(fix.word)
                }
            } else if completions.count >= 2, typedLength >= 3, explicit.isEmpty, manualCompletions.isEmpty,
               systemCompletions.isEmpty,
               let fix = rankedCorrections.first(where: { !$0.completes && $0.distance == 1 }),
               !fix.word.unicodeScalars.starts(with: prefix.unicodeScalars),
               // Cutting the typed letters back to a short function word (заг → за) is no fix while letters
               // are still being added; longer words keep their trailing-letter fixes (thinkk → think).
               // Обрізати набране до короткого службового слова (заг → за) — не виправлення, поки літери
               // додаються; довші слова зберігають виправлення зайвої літери в кінці.
               !(word.canComplete && fix.word.unicodeScalars.count <= 3
                 && prefix.unicodeScalars.starts(with: fix.word.unicodeScalars)),
               let completionMass = Self.combinedRank(rankedCompletions.map(rank)),
               standing(fix) >= completionMass + Self.correctionMargin {
                competingCorrection = word.matchingCase(localDisplay[fix.word] ?? learnedDisplay[fix.word] ?? fix.word)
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
        // Three words, or two with a slip, are a weaker reading than a fix of the whole word: alone when
        // there is no such fix, second when every part is a common word, otherwise not shown (measured:
        // shown freely it took the first place from 6–8% of two-mistake fixes).
        // Три слова або два з одруківкою — слабше прочитання, ніж виправлення цілого слова: саме, коли
        // такого виправлення немає; друге, коли всі частини вживані; інакше не показується.
        let usableSplit = split.flatMap { candidate -> (text: String, score: Int, wider: Bool)? in
            if candidate.wider {
                guard allCompletions.isEmpty, bestCorrection == nil || candidate.score >= Self.widerSplitBesideFix else { return nil }
                return candidate
            }
            return allCompletions.isEmpty || splitCompetes ? candidate : nil
        }
        var splitPosition = 0
        if [.german, .dutch, .swedish].contains(layout) { splitPosition = Int.max }
        else if let usableSplit, usableSplit.wider { splitPosition = bestCorrection == nil ? 0 : 1 }
        var orderedFixes = corrected
        let plainSplit = usableSplit.flatMap { !$0.wider && splitPosition == 0 ? $0 : nil }
        if let usableSplit = plainSplit, let fix = wholeFix, fix.place >= 2,
           fix.candidate.distance == 1, fix.place < orderedFixes.count,
           rank(fix.candidate) + Self.slipOverMissedSpace > usableSplit.score {
            // Fixes that only begin like the typed letters lead; the whole-word fix takes the split's slot.
            // Попереду виправлення, які лише починаються як набране; ціле слово займає місце розділення.
            orderedFixes.insert(orderedFixes.remove(at: fix.place), at: 1)
            splitPosition = 2
        } else if let usableSplit = plainSplit, let fix = wholeFix, fix.place < 2, fix.candidate.distance == 1,
                rank(fix.candidate) + Self.slipOverMissedSpace > usableSplit.score {
            // One slip is likelier than a missed space between two words that happen to exist:
            // «пепевір» is «перевір», not «Пепе вір» (owner, 2026-12-30).
            // Одна одруківка ймовірніша за пропущений пробіл між словами, що випадково існують.
            splitPosition = fix.place + 1
        }
        let unheld = known || !explicit.isEmpty ? nil : vocabulary.index.flatMap { unheldWord(prefix, layout: layout, index: $0) }
        if let unheld {
            let fixed = word.matchingCase(unheld.word)
            orderedFixes = [fixed] + orderedFixes.filter { KeyboardWord.completionKey($0) != unheld.word }
            competingCorrection = fixed
            splitPosition = max(1, splitPosition)
        }
        let revising = word.revising
        var forms: [String] = []
        var formsFirst = false
        if known && revising, let index = vocabulary.index {
            if let morphology = vocabulary.morphology, let constraint,
               let grammatical = grammaticalForms(of: word, index: index, morphology: morphology,
                                                  constraint: constraint, rank: rank) {
                forms = grammatical
                formsFirst = !inherited && !grammatical.isEmpty && morphology.verdict(constraint, for: prefix) < 0
            } else {
                forms = otherForms(of: word, index: index, vocabulary: vocabulary, rank: rank)
            }
        }
        return Match(known: known, completions: word.options(allCompletions),
                     corrections: word.options(explicit + orderedFixes), preferred: word.options(explicit),
                     contextualCompletion: completions.first { phraseWeights[KeyboardWord.completionKey($0)] != nil },
                     competingCorrection: competingCorrection, split: usableSplit?.text,
                     splitPosition: splitPosition, splitCompetes: splitCompetes, forms: word.options(forms),
                     formsFirst: formsFirst,
                     indexed: vocabulary.index != nil,
                     // Not a name in the middle of a sentence, not two words, not a shortcut of the user's.
                     // Не ім'я посеред речення, не два слова, не власне скорочення користувача.
                     confident: unheld.map { .init(word: word.matchingCase($0.word), margin: 9_999, cost: 0.15,
                                                   rank: max(Match.confidentRank, $0.frequency)) } ?? (usableSplit == nil && explicit.isEmpty && word.text.allSatisfy(\.isLetter)
                        && !(word.text.first?.isUppercase == true && word.previous != nil) ? confidentFix : nil),
                     addsHeldLetters: unheld != nil)
    }

    /// The most frequent word that differs from the typed letters only by skipped holds: і for ї, г for ґ.
    /// Найчастіше слово, що відрізняється від набраного лише пропущеними утриманнями: і замість ї, г замість ґ.
    private func unheldWord(_ typed: String, layout: KeyboardLayout, index: KeyboardLexiconIndex) -> KeyboardLexiconIndex.Candidate? {
        let paired = layout.paired
        guard !paired.isEmpty, typed.count >= 2 else { return nil }
        let places = typed.indices.filter { paired[typed[$0]] != nil }
        guard !places.isEmpty, places.count <= 6 else { return nil }
        var best: KeyboardLexiconIndex.Candidate?
        for mask in 1..<(1 << places.count) {
            var letters = Array(typed)
            for (bit, place) in places.enumerated() where mask & (1 << bit) != 0 {
                letters[typed.distance(from: typed.startIndex, to: place)] = paired[typed[place]]!
            }
            guard let found = index.candidate(for: String(letters)) else { continue }
            if best.map({ found.frequency > $0.frequency }) ?? true { best = found }
        }
        return best
    }

    /// How much a one-edit fix of an unknown word may trail the leading completion and still take the
    /// second slot (сеа → села beside сеанс). Held-out typing (KeyboardTypingEvaluationTests): smaller
    /// margins add no fixes but cost keystroke savings (uk 34.4% at 1000, 33.7% at 0).
    /// Наскільки виправлення однієї літери може поступатися першому доповненню й усе ж посісти друге місце.
    static let correctionMargin = 1_000

    /// What one mistake costs a fix, in rank points (1000 = ten times rarer); see `KeyboardTypoModel.cost`.
    /// Скільки коштує виправленню одна помилка, у пунктах рейтингу (1000 = удесятеро рідше).
    static let mistakePenalty = 3_500

    /// What a fix pays on top when the typed letters only begin it (прогарм → програма).
    /// Доплата виправлення, якщо набране лише починає слово.
    static let unfinishedFixPenalty = 1_000

    /// How far a fix must outrank a word the bundled pack knows, after paying for its mistake, to be offered.
    /// Наскільки виправлення, заплативши за помилку, має випереджати слово з вбудованого словника.
    static let knownWordMargin = 500

    /// Most trie nodes one correction search may visit.
    /// Найбільше вузлів дерева на один пошук виправлень.
    static let correctionSearchNodes = 24_000

    /// Largest rank change from the word after the caret's word.
    /// Найбільша зміна рейтингу від слова, що йде після слова біля курсора.
    static let followingWordBoost = 2_400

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
                           layout: KeyboardLayout) -> (text: String, score: Int, wider: Bool)? {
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
                return (String(original[..<cut]) + " " + String(original[cut...]), 9_000, false)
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
            if let previous = word.previous, vocabulary.context.count(after: previous, of: left.word) != nil {
                score += 800
            }
            if vocabulary.context.count(after: left.word, of: right.word) != nil { score += 1_200 }
            if !word.trailing.isEmpty && cut == caret { score += 3_000 }
            if best.map({ score > $0.score }) ?? true { best = (score, left.word, right.word) }
        }
        if let best { return (word.matchingCase(best.left + " " + best.right), best.score, false) }
        // No two whole words fit. Two more readings of text typed without spaces (owner, 2026-12-30): three
        // words (дякуюзадопомогу), and two words one of which has a slip (зустрінемосьзвтра). Both score
        // below a clean pair, so they never displace one.
        // Двох цілих слів немає. Ще два прочитання тексту без пробілів: три слова та два слова, одне з
        // яких з одруківкою. Обидва оцінюються нижче за чисту пару, тож ніколи її не витісняють.
        guard letters.count >= 6 else { return nil }
        var wider: (score: Int, words: [String])?
        func offer(_ score: Int, _ words: [String]) {
            if wider.map({ score > $0.score }) ?? true { wider = (score, words) }
        }
        for first in 1..<(letters.count - 1) {
            guard let left = part(letters[..<first]) else { continue }
            for second in (first + 1)..<letters.count {
                guard let middle = part(letters[first..<second]), let right = part(letters[second...]) else { continue }
                var score = min(left.frequency, middle.frequency, right.frequency) - Self.threeWordSplitPenalty
                if vocabulary.context.count(after: left.word, of: middle.word) != nil { score += 600 }
                if vocabulary.context.count(after: middle.word, of: right.word) != nil { score += 600 }
                offer(score, [left.word, middle.word, right.word])
            }
        }
        // A half with a slip must be at least four letters and one mistake away from a common word.
        // Половина з одруківкою — щонайменше чотири літери й одна помилка до вживаного слова.
        func mended(_ scalars: ArraySlice<Unicode.Scalar>) -> KeyboardLexiconIndex.Candidate? {
            guard scalars.count >= 4 else { return nil }
            var view = String.UnicodeScalarView(); view.append(contentsOf: scalars)
            let found = index.corrections(for: String(view), limit: 1, maximumNodes: 4_000, tolerance: 1)
            return found.first.flatMap { $0.frequency >= 3_000 && !$0.completes ? $0 : nil }
        }
        if letters.count <= 32 {
            for cut in 2..<(letters.count - 1) {
                if let left = part(letters[..<cut]), part(letters[cut...]) == nil, let right = mended(letters[cut...]) {
                    offer(min(left.frequency, right.frequency) - Self.mendedSplitPenalty
                          + (vocabulary.context.count(after: left.word, of: right.word) != nil ? 1_200 : 0), [left.word, right.word])
                } else if let right = part(letters[cut...]), part(letters[..<cut]) == nil, let left = mended(letters[..<cut]) {
                    offer(min(left.frequency, right.frequency) - Self.mendedSplitPenalty
                          + (vocabulary.context.count(after: left.word, of: right.word) != nil ? 1_200 : 0), [left.word, right.word])
                }
            }
        }
        return wider.flatMap { $0.score >= 1_500 ? (word.matchingCase($0.words.joined(separator: " ")), $0.score, true) : nil }
    }

    /// What a verb gains for agreeing with the subject of the sentence before (person, number, gender).
    /// Скільки отримує дієслово за узгодження з підметом попереднього речення (особа, число, рід).
    static let inheritedSubjectBoost = 900

    /// What a reading as three words, or as two words with a slip in one, gives up against a clean pair.
    /// Скільки поступається прочитання як трьох слів або двох слів з одруківкою в одному з них.
    static let threeWordSplitPenalty = 500
    static let mendedSplitPenalty = 1_500
    /// How much likelier one slip of the finger is than a missed space between two words that happen to
    /// exist: «пепевір» is «перевір», not «Пепе вір» (owner, 2026-12-30).
    /// Наскільки одна одруківка ймовірніша за пропущений пробіл між двома словами, які випадково існують.
    static let slipOverMissedSpace = 300
    /// From this score a three-word or mended reading is shown second, beside a fix of the whole word.
    /// Від цієї оцінки прочитання як трьох слів чи з одруківкою показується другим, поруч із виправленням.
    static let widerSplitBesideFix = 3_500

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

    /// How likely each letter is to come next in the word being typed; see `KeyboardTouchModel`.
    /// Наскільки ймовірна кожна літера наступною в слові, яке набирають; див. `KeyboardTouchModel`.
    func nextLetters(after prefix: String, layout: KeyboardLayout) -> [Character: Int] {
        let vocabulary = vocabulary(for: layout)
        var result: [Character: Int] = [:]
        for index in [vocabulary.index, localIndex, learnedIndex].compactMap({ $0 }) + companions {
            for (scalar, weight) in index.continuations(of: prefix) {
                result[Character(scalar)] = max(result[Character(scalar)] ?? 0, weight)
            }
        }
        // The key of a held letter leads to its words too. / Клавіша з утриманою літерою веде й до її слів.
        for (letter, held) in layout.paired {
            if let weight = result[held] { result[letter] = max(result[letter] ?? 0, weight) }
        }
        return result
    }

    /// A word the user erased letters in and finished by hand, which no dictionary knows, is learned at
    /// once (owner, 2026-12-30): it counts as chosen twice, which is what makes a learned word known.
    /// Слово, у якому користувач стер літери й дописав його власноруч і якого немає в жодному словнику,
    /// вивчається одразу: воно рахується обраним двічі, а саме це робить вивчене слово відомим.
    func learnTyped(_ text: String, after previous: String?, layout: KeyboardLayout) async {
        guard settings.learningEnabled, text.count >= 3 else { return }
        let vocabulary = vocabulary(for: layout)
        if localLayout != layout { rebuildLocalIndex(layout) }
        let key = KeyboardWord.completionKey(text)
        guard !(vocabulary.index?.contains(key) ?? vocabulary.known.contains(key)),
              localIndex?.contains(key) != true, !systemWords.contains(key) else { return }
        // «моі» is a skipped hold, not a new word: once learned, it would never be put right again.
        // «моі» — пропущене утримання, а не нове слово: вивчене, воно більше ніколи б не виправлялося.
        if let index = vocabulary.index, unheldWord(key, layout: layout, index: index) != nil { return }
        if personalLayout != layout {
            learned = await KeyboardLearningStore.shared.load(layout, settings: settings)
            personalLayout = layout
        }
        for _ in min(2, learned?.words[key]?.count ?? 0)..<2 {
            await recordChoice(text, after: previous, layout: layout)
        }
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
        // The table is read straight from the mapped file; the object tree a JSON decoder builds for it took
        // 130 ms and 32 MB (measured on a Mac, 2026-12-30).
        // Таблиця читається просто з відображеного файлу: дерево об'єктів декодера JSON коштувало 130 мс і 32 МБ.
        var combined = Context()
        if let data = layout.resourceURL("context-\(layout.rawValue)", withExtension: "json")
            .flatMap({ try? Data(contentsOf: $0, options: .mappedIfSafe) }) {
            combined.corpus = KeyboardContextTable(json: data)
                ?? KeyboardContextTable(((try? JSONDecoder().decode([String: [StoredContextWord]].self, from: data)) ?? [:])
                    .mapValues { $0.map { ContextWord(word: $0.word, count: $0.count) } })
        }
        let overrides = layout.resourceURL("overrides", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: Overrides].self, from: $0) }?[layout.rawValue]
        for (previous, next) in overrides?.contexts ?? [:] {
            let key = KeyboardWord.completionKey(previous)
            let authored = Set(next.map(KeyboardWord.completionKey))
            let other = (combined.corpus[key] ?? []).filter { !authored.contains($0.word) }
            combined.authored[key] = next.enumerated().map {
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
