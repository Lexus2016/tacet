import Foundation

/// Keyboard features the user switches in the app. A missing value keeps its default, so an older saved
/// record stays readable. / Можливості клавіатури, які вмикають у застосунку; відсутнє значення — типове.
struct KeyboardOptions: Codable, Equatable, Sendable {
    var glide = true
    var symbols = true
    var numberRow = false
    var mixesLanguages = false
    var clipboardHistory = false
    var dictatesInPlace = true
    var smartSpacing = true

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        glide = try values.decodeIfPresent(Bool.self, forKey: .glide) ?? glide
        symbols = try values.decodeIfPresent(Bool.self, forKey: .symbols) ?? symbols
        numberRow = try values.decodeIfPresent(Bool.self, forKey: .numberRow) ?? numberRow
        mixesLanguages = try values.decodeIfPresent(Bool.self, forKey: .mixesLanguages) ?? mixesLanguages
        clipboardHistory = try values.decodeIfPresent(Bool.self, forKey: .clipboardHistory) ?? clipboardHistory
        dictatesInPlace = try values.decodeIfPresent(Bool.self, forKey: .dictatesInPlace) ?? dictatesInPlace
        smartSpacing = try values.decodeIfPresent(Bool.self, forKey: .smartSpacing) ?? smartSpacing
    }

    /// The user's other languages written in the same alphabet, at most two.
    /// Інші мови користувача тією ж абеткою, щонайбільше дві.
    static func companions(of layout: KeyboardLayout, among selected: [KeyboardLayout]) -> [KeyboardLayout] {
        guard !layout.usesPinyin, layout != .hindi else { return [] }
        return Array(selected.filter {
            $0 != layout && !$0.usesPinyin && $0 != .hindi && $0.isCyrillic == layout.isCyrillic
        }.prefix(2))
    }
}

/// Copied texts the user asked the keyboard to remember. Kept in the device keychain, never sent anywhere.
/// Скопійовані тексти, які користувач попросив запам'ятовувати. Лежать у сховищі ключів пристрою й нікуди
/// не надсилаються.
struct KeyboardClipboard: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        let text: String
        var date: Date
        var pinned = false
    }
    static let maximumItems = 30
    static let maximumLength = 4_000
    static let lifetime: TimeInterval = 24 * 3600

    var items: [Item] = []

    /// One-time codes are not worth keeping. / Одноразові коди зберігати не варто.
    static func remembers(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, text.count <= maximumLength else { return false }
        return !(trimmed.count <= 8 && trimmed.allSatisfy { $0.isNumber || $0 == "-" || $0 == " " })
    }

    mutating func add(_ text: String, now: Date = Date()) {
        guard Self.remembers(text) else { return }
        if let index = items.firstIndex(where: { $0.text == text }) {
            var item = items.remove(at: index)
            item.date = now
            items.insert(item, at: 0)
        } else {
            items.insert(Item(text: text, date: now), at: 0)
        }
        self = pruned(now: now)
    }

    func pruned(now: Date = Date()) -> Self {
        var result = self
        result.items.removeAll { !$0.pinned && now.timeIntervalSince($0.date) > Self.lifetime }
        while result.items.count > Self.maximumItems, let index = result.items.lastIndex(where: { !$0.pinned }) ?? result.items.indices.last {
            result.items.remove(at: index)
        }
        return result
    }

    /// Pinned first, then the newest. / Спершу закріплені, далі найновіші.
    var ordered: [Item] { items.filter(\.pinned) + items.filter { !$0.pinned } }
}

/// Texts dictated on the keyboard, and texts a voice edit replaced: the safety net when the field lost them.
/// Kept in the device keychain for a week, never sent anywhere.
/// Тексти, продиктовані з клавіатури, і тексти, які замінила голосова правка: страховка, коли поле їх
/// утратило. Лежать у сховищі ключів пристрою тиждень і нікуди не надсилаються.
struct KeyboardDictations: Codable, Equatable, Sendable {
    static let maximumItems = 30
    static let maximumCharacters = 60_000
    static let lifetime: TimeInterval = 7 * 86_400
    var items: [KeyboardClipboard.Item] = []

    mutating func add(_ text: String, now: Date = Date()) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        items.removeAll { $0.text == text && !$0.pinned }
        items.insert(.init(text: text, date: now), at: 0)
        self = pruned(now: now)
    }

    func pruned(now: Date = Date()) -> Self {
        var result = self
        result.items.removeAll { !$0.pinned && now.timeIntervalSince($0.date) > Self.lifetime }
        while result.items.count > 1, result.items.count > Self.maximumItems
                || result.items.reduce(0, { $0 + $1.text.count }) > Self.maximumCharacters {
            result.items.remove(at: result.items.lastIndex { !$0.pinned } ?? result.items.count - 1)
        }
        return result
    }
}

/// What a held key gives: the signs of the Mac key in the same place (owner, 2026-12-31). The digit above a
/// letter comes with its Shift sign; keys the phone does not have go to the letter in their place or, when
/// the row is shorter, to its last letter. Letters whose Mac key carries no sign give none.
/// Що дає утримана клавіша: знаки клавіші Mac на тому самому місці. Цифра над літерою — разом зі знаком її
/// Shift; клавіші, яких немає на телефоні, дістаються літері на їхньому місці або, якщо ряд коротший, його
/// останній літері. Літери, на чиїй клавіші Mac знаків немає, їх і не дають.
enum KeyboardHeldSymbols {
    private static let digits = "1234567890"
    /// Right of the letters: the number row's last two keys with the brackets below them; the keys beside L;
    /// the keys beside M. / Праворуч від літер: дві останні клавіші цифрового ряду з дужками під ними;
    /// клавіші біля L; клавіші біля M.
    private static let beside: [(first: Int, keys: [String])] = [
        (10, ["-_[{", "=+]}\\|"]), (9, [";:", "'\"’«»"]), (7, [",.<", ".,>", "/?.,"]),
    ]
    private static let guests: [KeyboardLayout: [Character: String]] = [
        .ukrainian: ["и": "ы", "е": "ёэ", "ь": "ъ"],
        .russian: ["и": "і", "е": "є", "ы": "ї", "г": "ґ"],
    ]

    /// Shift with a digit in the macOS layout of the language (read with UCKeyTranslate), then the sign printed
    /// on the key where it differs. French and Czech have digits under Shift, so they use the printed signs.
    /// Shift із цифрою в розкладці macOS цієї мови, далі знак, надрукований на клавіші, якщо він інший.
    /// У французькій і чеській під Shift цифри, тож вони мають надруковані знаки.
    static func shifted(_ digit: Character, layout: KeyboardLayout) -> [String] {
        guard let place = digits.firstIndex(of: digit) else { return [] }
        let printed = "!@#$%^&*()"
        let own = switch layout {
        case .ukrainian, .russian: "!\"№;%:?*()"
        case .german: "!\"§$%&/()="
        case .spanish: "!\"·$%&/()="
        case .italian: "!\"£$%&/()="
        case .portuguese: "!\"#$%&/()="
        case .swedish: "!\"#€%&/()="
        default: printed
        }
        let offset = digits.distance(from: digits.startIndex, to: place)
        var result = [String(Array(own)[offset])]
        let other = String(Array(printed)[offset])
        if !result.contains(other) { result.append(other) }
        if digit == "4", layout.isCyrillic { result.append("₴") }
        return result
    }

    /// What a digit key itself gives when held. The Mac's minus and plus stand right of the zero, and here
    /// the zero is the last key of its row, so it takes them (owner, 2026-12-31).
    /// Що дає утримана клавіша-цифра. Мінус і плюс на Mac стоять праворуч від нуля, а тут нуль — остання
    /// клавіша ряду, тож вони дістаються йому.
    static func options(forDigit digit: Character, layout: KeyboardLayout) -> [String] {
        shifted(digit, layout: layout) + (digit == "0" ? ["-", "+", "=", "_"] : []) + punctuation(for: digit)
    }

    static func symbols(row: Int, index: Int, layout: KeyboardLayout, digits showsDigits: Bool) -> [String] {
        guard beside.indices.contains(row), layout.letters.indices.contains(row) else { return [] }
        let count = layout.letters[row].count
        var result: [String] = []
        if row == 0, showsDigits, index < digits.count {
            let digit = Array(digits)[index]
            result = [String(digit)] + shifted(digit, layout: layout)
            if index == 0 { result += ["~", "`"] }
            if digit == "0" { result += ["-", "+"] }
        }
        let (first, keys) = beside[row]
        for (place, signs) in keys.enumerated() where min(first + place, count - 1) == index {
            for sign in signs.map(String.init) where !result.contains(sign) { result.append(sign) }
        }
        return result
    }

    /// Accents first where the language has them, then the signs, then letters of the neighbour language.
    /// Спершу літери з діакритикою, далі знаки, далі літери сусідньої мови.
    static func options(for letter: Character, layout: KeyboardLayout, symbols: [String]) -> [String] {
        layout.alternatives(for: letter).map(String.init) + symbols + (guests[layout]?[letter] ?? "").map(String.init)
    }

    static func punctuation(for character: Character) -> [String] {
        switch character {
        case "-": ["–", "—", "•"]
        case "/": ["\\"]
        case "“": ["„", "”", "«", "»", "\""]
        case ".": ["…"]
        case "?": ["¿"]
        case "!": ["¡"]
        case "'": ["’", "‘", "`"]
        case "0": ["°"]
        case "&": ["§"]
        case "₴": ["$", "€", "£", "¥"]
        default: []
        }
    }
}
