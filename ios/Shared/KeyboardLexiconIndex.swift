import Foundation

/// A frozen Unicode trie. Only visited pages and returned words enter memory.
/// Незмінне дерево символів: у пам'ять потрапляють відвідані сторінки й вибрані слова.
struct KeyboardLexiconIndex: Sendable {
    struct Candidate: Equatable, Sendable {
        let word: String
        let frequency: Int
        var distance = 0
        /// The typed text, mistakes included, only begins this word.
        /// Набране разом з помилками лише починає це слово.
        var completes = false
    }

    enum PackError: Error { case invalidHeader }
    private let data: Data
    let wordCount: Int
    private let nodeCount: Int
    private let nodesOffset: Int
    private let termsOffset: Int
    private let stringsOffset: Int
    private static let missing = UInt32.max

    init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    init(data: Data) throws {
        guard data.count >= 32, data.prefix(8) == Data("TWLEX001".utf8) else { throw PackError.invalidHeader }
        let fields: [Int] = data.withUnsafeBytes { bytes in
            stride(from: 8, to: 32, by: 4).map { Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: $0, as: UInt32.self))) }
        }
        let (nodes, terms, nodeStart, termStart, stringStart, length) = (fields[0], fields[1], fields[2], fields[3], fields[4], fields[5])
        guard nodes > 0, terms > 0, nodeStart == 32, length == data.count,
              UInt64(nodeStart) + UInt64(nodes) * 20 == UInt64(termStart),
              UInt64(termStart) + UInt64(terms) * 12 == UInt64(stringStart), stringStart < length else {
            throw PackError.invalidHeader
        }
        self.data = data
        nodeCount = nodes
        wordCount = terms
        nodesOffset = nodeStart
        termsOffset = termStart
        stringsOffset = stringStart
    }

    static func bundledURL(for layout: KeyboardLayout) -> URL? {
        layout.resourceURL("lexicon-\(layout.rawValue)", withExtension: "twlx")
    }

    /// Build the same compact index for the small personal/system vocabulary, off the main actor.
    /// Те саме компактне дерево для невеликого особистого/системного словника, поза головним потоком.
    static func personal(_ words: [String: Int]) -> Self? {
        guard !words.isEmpty, words.count <= 4_096 else { return nil }
        struct Node {
            let scalar: UInt32
            var children: [UInt32: Int] = [:]
            var terminal = UInt32.max
            var best = UInt32.max
        }
        let terms = words.sorted { $0.key < $1.key }
        var nodes = [Node(scalar: 0)]
        for (term, entry) in terms.enumerated() {
            guard (1...48).contains(entry.key.unicodeScalars.count) else { continue }
            var current = 0
            for scalar in entry.key.unicodeScalars {
                if let next = nodes[current].children[scalar.value] { current = next }
                else {
                    let next = nodes.count
                    nodes[current].children[scalar.value] = next
                    nodes.append(Node(scalar: scalar.value))
                    current = next
                }
            }
            nodes[current].terminal = UInt32(term)
        }
        func score(_ term: UInt32) -> Int { term < UInt32(terms.count) ? terms[Int(term)].value : -1 }
        for index in nodes.indices.reversed() {
            var best = nodes[index].terminal
            for child in nodes[index].children.values where score(nodes[child].best) > score(best) { best = nodes[child].best }
            nodes[index].best = best
        }
        var siblings = Array(repeating: UInt32.max, count: nodes.count)
        var first = siblings
        for index in nodes.indices {
            let children = nodes[index].children.values.sorted {
                let a = score(nodes[$0].best), b = score(nodes[$1].best)
                return a == b ? $0 < $1 : a > b
            }
            if let child = children.first { first[index] = UInt32(child) }
            for pair in zip(children, children.dropFirst()) { siblings[pair.0] = UInt32(pair.1) }
        }
        var strings = Data(), termData = Data(), nodeData = Data()
        func append(_ value: UInt32, to data: inout Data) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        for entry in terms {
            let bytes = Data(entry.key.utf8)
            append(UInt32(strings.count), to: &termData)
            append(UInt32(bytes.count), to: &termData)
            append(UInt32(clamping: max(0, entry.value)), to: &termData)
            strings.append(bytes)
        }
        for index in nodes.indices {
            for value in [nodes[index].scalar, first[index], siblings[index], nodes[index].terminal, nodes[index].best] {
                append(value, to: &nodeData)
            }
        }
        var data = Data("TWLEX001".utf8)
        for value in [nodes.count, terms.count, 32, 32 + nodeData.count,
                      32 + nodeData.count + termData.count, 32 + nodeData.count + termData.count + strings.count] {
            append(UInt32(value), to: &data)
        }
        data.append(nodeData); data.append(termData); data.append(strings)
        return try? Self(data: data)
    }

    func contains(_ text: String) -> Bool {
        data.withUnsafeBytes { bytes in
            let view = view(bytes)
            guard let node = view.find(KeyboardWord.completionKey(text)) else { return false }
            return view.field(node, 12) < UInt32(wordCount)
        }
    }

    func candidate(for text: String) -> Candidate? {
        data.withUnsafeBytes { bytes in
            let view = view(bytes)
            guard let node = view.find(KeyboardWord.completionKey(text)) else { return nil }
            return view.term(view.field(node, 12))
        }
    }

    /// The letters that can follow `prefix`, each with the frequency of the best word it leads to.
    /// Літери, які можуть іти після `prefix`, кожна з частотою найкращого слова, до якого веде.
    func continuations(of prefix: String) -> [Unicode.Scalar: Int] {
        data.withUnsafeBytes { bytes in
            let view = view(bytes)
            guard let node = view.find(KeyboardWord.completionKey(prefix)) else { return [:] }
            var result: [Unicode.Scalar: Int] = [:]
            view.children(node) { child in
                if let scalar = Unicode.Scalar(view.field(child, 0)) { result[scalar] = view.bestScore(child) }
            }
            return result
        }
    }

    /// Words whose letters the path passes in order, best explained first.
    /// Слова, літери яких шлях проходить по порядку, від найкраще поясненого.
    func words(along path: KeyboardGlidePath, limit: Int = 12, maximumNodes: Int = 60_000) -> [(Candidate, score: Int)] {
        data.withUnsafeBytes { bytes in
            let view = view(bytes)
            var found: [(Candidate, score: Int)] = []
            var visited = 0
            func walk(_ node: UInt32, at index: Int, last: UInt32, depth: Int) {
                guard visited < maximumNodes, depth <= 32 else { return }
                visited += 1
                if depth >= 2, path.endsNear(last), let candidate = view.term(view.field(node, 12)) {
                    found.append((candidate, path.score(candidate)))
                }
                view.children(node) { child in
                    let letter = view.field(child, 0)
                    // Signs without a key of their own (apostrophe, hyphen) are not drawn.
                    // Знаки без власної клавіші (апостроф, дефіс) не малюються.
                    guard path.hasKey(letter) else {
                        if letter == 0x27 || letter == 0x2D { walk(child, at: index, last: last, depth: depth) }
                        return
                    }
                    if depth == 0, !path.startsNear(letter) { return }
                    guard let next = path.next(letter, from: index) else { return }
                    walk(child, at: next, last: letter, depth: depth + 1)
                }
            }
            walk(0, at: 0, last: 0, depth: 0)
            return Array(found.sorted { $0.score == $1.score ? $0.0.word < $1.0.word : $0.score > $1.score }.prefix(limit))
        }
    }

    func completions(for prefix: String, limit: Int = 8) -> [Candidate] {
        guard limit > 0 else { return [] }
        return data.withUnsafeBytes { bytes in
            let view = view(bytes)
            guard let start = view.find(KeyboardWord.completionKey(prefix)) else { return [] }
            return completions(view, from: start, limit: limit)
        }
    }

    /// The most frequent words below a node, without the word that ends at the node itself.
    /// Найчастіші слова під вузлом, без слова, що закінчується в самому вузлі.
    private func completions(_ view: View, from start: UInt32, limit: Int) -> [Candidate] {
        // Heap priorities are subtree frequency upper bounds, so only promising branches open.
        // Пріоритет — найбільша частота в піддереві; відкриваємо лише перспективні гілки.
        var heap = Heap()
        heap.push(.init(node: start, terminal: false, score: view.bestScore(start)))
        var queued: Set<UInt32> = [start]
        var result: [Candidate] = []
        var visited = 0
        while let item = heap.pop(), result.count < min(limit, 32), visited < 8_192 {
            visited += 1
            if item.terminal {
                if item.node != start, let candidate = view.term(view.field(item.node, 12)) { result.append(candidate) }
                continue
            }
            let terminal = view.field(item.node, 12)
            if let candidate = view.term(terminal) {
                heap.push(.init(node: item.node, terminal: true, score: candidate.frequency))
            }
            view.children(item.node) { child in
                guard queued.count < 8_192, queued.insert(child).inserted else { return }
                heap.push(.init(node: child, terminal: false, score: view.bestScore(child)))
            }
        }
        return result
    }

    /// What one mistake costs a candidate when the shortlist is cut, in rank points (1000 = ten times rarer).
    /// Скільки коштує кандидатові одна помилка під час відбору короткого списку, у пунктах рейтингу.
    static let shortlistPenalty = 2_000

    /// Words within `tolerance` mistakes of the typed text. Beyond one mistake the first letter must be
    /// one of `firstLetters` (the typed one, its neighbours on the keyboard, the second typed letter):
    /// people rarely miss the first letter by far, and it keeps the search to a fraction of the tree.
    /// With `prefixTolerance`, words that only begin like the typed text are found too (`completes`).
    /// Слова в межах `tolerance` помилок від набраного. Понад одну помилку перша літера має бути з
    /// `firstLetters`: першу літеру рідко плутають сильно, і пошук обходить лише частину дерева.
    /// З `prefixTolerance` знаходяться й слова, які лише починаються як набране (`completes`).
    func corrections(for text: String, limit: Int = 8, maximumNodes: Int = 24_000, tolerance: Int? = nil,
                     firstLetters: Set<UInt32>? = nil, prefixTolerance: Int = 0) -> [Candidate] {
        let input = KeyboardWord.completionKey(text).unicodeScalars.map(\.value)
        guard (3...48).contains(input.count), limit > 0, maximumNodes > 0 else { return [] }
        let widest = tolerance ?? KeyboardWord.correctionTolerance(typedLength: input.count)
        guard widest > 0 else { return [] }
        // Each wider search has its own budget, so a large pack cannot run out of nodes before the words
        // one mistake away are found; a wider search repeats the narrower ones and adds to them.
        // Кожен ширший пошук має власний бюджет, тож великий словник не вичерпає вузли раніше, ніж
        // знайдуться слова з однією помилкою; ширший пошук повторює вужчі й доповнює їх.
        var merged: [String: Candidate] = [:]
        for tolerance in 1...widest {
            for candidate in search(input, limit: limit, maximumNodes: maximumNodes, tolerance: tolerance,
                                    firstLetters: firstLetters, prefixTolerance: min(prefixTolerance, tolerance))
            where merged[candidate.word] == nil {
                merged[candidate.word] = candidate
            }
        }
        let penalty = Self.shortlistPenalty
        return Array(merged.values.sorted {
            let a = $0.frequency - penalty * $0.distance, b = $1.frequency - penalty * $1.distance
            if a != b { return a > b }
            return $0.word < $1.word
        }.prefix(min(limit, 48)))
    }

    private func search(_ input: [UInt32], limit: Int, maximumNodes: Int, tolerance: Int,
                        firstLetters: Set<UInt32>?, prefixTolerance: Int) -> [Candidate] {
        data.withUnsafeBytes { bytes in
            let view = view(bytes)
            var found: [Candidate] = []
            var beginnings: [(node: UInt32, distance: Int)] = []
            var visited = 0
            var seen: Set<UInt32> = [0]
            // Reuse a narrow edit-distance band at each trie depth. Siblings overwrite the same row.
            // Повторно використовуємо вузьку смугу відстаней для всіх сусідніх вузлів одного рівня.
            let width = input.count + 1
            var cells = Array(repeating: tolerance + 1, count: width * (width + tolerance))
            for column in 0...input.count { cells[column] = column }
            func search(_ node: UInt32, preceding: UInt32?, depth: Int, allowed: Int) {
                guard visited < maximumNodes, depth <= input.count + allowed, seen.insert(node).inserted else { return }
                visited += 1
                let scalar = view.field(node, 0)
                let row = depth * width
                let previous = row - width
                let first = max(1, depth - tolerance)
                let last = min(input.count, depth + tolerance)
                cells[row] = depth
                if first > 1 { cells[row + first - 1] = tolerance + 1 }
                var minimum = depth
                var endsOnTypedLetter = false
                for column in first...last {
                    let diagonal = cells[previous + column - 1] + (scalar == input[column - 1] ? 0 : 1)
                    var cost = min(cells[row + column - 1] + 1, cells[previous + column] + 1, diagonal)
                    var swapped = false
                    if column > 1, let preceding, scalar == input[column - 2], preceding == input[column - 1] {
                        let swap = cells[previous - width + column - 2] + 1
                        if swap <= cost { cost = swap; swapped = true }
                    }
                    cells[row + column] = cost
                    minimum = min(minimum, cost)
                    if column == input.count { endsOnTypedLetter = swapped || diagonal == cost }
                }
                if last < input.count { cells[row + last + 1] = tolerance + 1 }
                let distance = last == input.count ? cells[row + input.count] : tolerance + 1
                if distance > 0, distance <= allowed, var candidate = view.term(view.field(node, 12)) {
                    candidate.distance = distance
                    found.append(candidate)
                }
                // The typed letters, mistakes included, end here and the word goes on below.
                // Набрані літери разом з помилками закінчуються тут, а слово триває нижче.
                if distance > 0, distance <= min(allowed, prefixTolerance), endsOnTypedLetter,
                   view.field(node, 4) < UInt32(nodeCount) {
                    beginnings.append((node, distance))
                }
                guard minimum <= allowed else { return }
                view.children(node) { child in search(child, preceding: scalar, depth: depth + 1, allowed: allowed) }
            }
            view.children(0) { child in
                let near = tolerance == 1 || firstLetters?.contains(view.field(child, 0)) != false
                search(child, preceding: nil, depth: 1, allowed: near ? tolerance : 1)
            }
            let penalty = Self.shortlistPenalty
            if !beginnings.isEmpty {
                beginnings.sort { view.bestScore($0.node) - penalty * $0.distance > view.bestScore($1.node) - penalty * $1.distance }
                let whole = Set(found.map(\.word))
                var offered = Set<String>()
                for beginning in beginnings.prefix(6) {
                    for var candidate in completions(view, from: beginning.node, limit: 3)
                    where !whole.contains(candidate.word) && offered.insert(candidate.word).inserted {
                        candidate.distance = beginning.distance
                        candidate.completes = true
                        found.append(candidate)
                    }
                }
            }
            return Array(found.sorted {
                let a = $0.frequency - penalty * $0.distance, b = $1.frequency - penalty * $1.distance
                if a != b { return a > b }
                return $0.word < $1.word
            }.prefix(min(limit, 48)))
        }
    }

    private func view(_ bytes: UnsafeRawBufferPointer) -> View {
        View(bytes: bytes, nodeCount: nodeCount, termCount: wordCount,
             nodes: nodesOffset, terms: termsOffset, strings: stringsOffset)
    }

    private struct View {
        let bytes: UnsafeRawBufferPointer
        let nodeCount: Int
        let termCount: Int
        let nodes: Int
        let terms: Int
        let strings: Int

        func uint(_ offset: Int) -> UInt32 {
            UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }

        func field(_ node: UInt32, _ offset: Int) -> UInt32 {
            guard node < UInt32(nodeCount) else { return KeyboardLexiconIndex.missing }
            return uint(nodes + Int(node) * 20 + offset)
        }

        func term(_ index: UInt32) -> Candidate? {
            guard index < UInt32(termCount) else { return nil }
            let start = terms + Int(index) * 12
            let offset = Int(uint(start)), length = Int(uint(start + 4))
            guard length > 0, UInt64(strings) + UInt64(offset) + UInt64(length) <= UInt64(bytes.count),
                  let word = String(bytes: bytes[(strings + offset)..<(strings + offset + length)], encoding: .utf8) else { return nil }
            return Candidate(word: word, frequency: Int(uint(start + 8)))
        }

        func bestScore(_ node: UInt32) -> Int {
            let best = field(node, 16)
            guard best < UInt32(termCount) else { return 0 }
            return Int(uint(terms + Int(best) * 12 + 8))
        }

        func children(_ node: UInt32, _ action: (UInt32) -> Void) {
            var child = field(node, 4)
            var seen = 0
            // Invalid references and cycles in damaged packs cannot read outside the mapped data.
            // Пошкоджені посилання й цикли не дають вийти за межі даних.
            while child < UInt32(nodeCount), seen < min(nodeCount, 1_024) {
                action(child)
                child = field(child, 8)
                seen += 1
            }
        }

        func find(_ prefix: String) -> UInt32? {
            var node: UInt32 = 0
            for scalar in prefix.unicodeScalars {
                var match: UInt32?
                children(node) { if field($0, 0) == scalar.value { match = $0 } }
                guard let match else { return nil }
                node = match
            }
            return node
        }
    }

    private struct Heap {
        struct Item {
            let node: UInt32
            let terminal: Bool
            let score: Int
        }
        var items: [Item] = []
        mutating func push(_ item: Item) {
            items.append(item)
            var index = items.count - 1
            while index > 0 {
                let parent = (index - 1) / 2
                guard items[index].score > items[parent].score else { break }
                items.swapAt(index, parent)
                index = parent
            }
        }
        mutating func pop() -> Item? {
            guard !items.isEmpty else { return nil }
            if items.count == 1 { return items.removeLast() }
            let first = items[0]
            items[0] = items.removeLast()
            var index = 0
            while index * 2 + 1 < items.count {
                var child = index * 2 + 1
                if child + 1 < items.count, items[child + 1].score > items[child].score { child += 1 }
                guard items[child].score > items[index].score else { break }
                items.swapAt(child, index)
                index = child
            }
            return first
        }
    }
}
