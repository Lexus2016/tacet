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

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        glide = try values.decodeIfPresent(Bool.self, forKey: .glide) ?? glide
        symbols = try values.decodeIfPresent(Bool.self, forKey: .symbols) ?? symbols
        numberRow = try values.decodeIfPresent(Bool.self, forKey: .numberRow) ?? numberRow
        mixesLanguages = try values.decodeIfPresent(Bool.self, forKey: .mixesLanguages) ?? mixesLanguages
        clipboardHistory = try values.decodeIfPresent(Bool.self, forKey: .clipboardHistory) ?? clipboardHistory
        dictatesInPlace = try values.decodeIfPresent(Bool.self, forKey: .dictatesInPlace) ?? dictatesInPlace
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

/// The symbol a letter key gives when held: digits on the top row, common signs below.
/// Символ, який дає утримана літерна клавіша: цифри у верхньому ряду, вживані знаки нижче.
enum KeyboardHeldSymbols {
    /// The Mac's number keys: digits on the top row, below them what Shift gives with the same keys in the
    /// macOS layout of that language (read from macOS 27 with UCKeyTranslate). French and Czech have digits
    /// under Shift there, so they use the signs of the U.S. layout.
    /// Цифрові клавіші Mac: цифри у верхньому ряду, під ними те, що ці самі клавіші дають із Shift у розкладці
    /// macOS цієї мови. У французькій і чеській там під Shift цифри, тож вони мають знаки розкладки U.S.
    private static let digits = "1234567890-="
    private static func shifted(_ layout: KeyboardLayout) -> String {
        switch layout {
        case .ukrainian, .russian: "!\"№;%:?*()_+"
        case .german: "!\"§$%&/()=?"
        case .spanish: "!\"·$%&/()=?"
        case .italian: "!\"£$%&/()=?"
        case .portuguese: "!\"#$%&/()=?"
        case .swedish: "!\"#€%&/()=?"
        default: "!@#$%^&*()_+"
        }
    }
    /// The bottom row: common signs the two rows above do not have.
    /// Нижній ряд: вживані знаки, яких немає у двох верхніх.
    private static func rest(_ layout: KeyboardLayout) -> String {
        switch layout {
        case .ukrainian, .russian: ",.'@#&/+₴~"
        case .german, .spanish, .italian, .portuguese, .swedish: "-,.':@#"
        default: "-,.?':/"
        }
    }
    /// Close relatives of a sign, offered beside it. / Близькі до знака, пропонуються поруч із ним.
    private static let relatives: [String: String] = [
        "\"": "«»„", "-": "–—", "=": "+", "(": ")", "$": "€₴", "₴": "$€", "'": "’\"", ":": ";", "/": "\\", "#": "№",
    ]
    private static let guests: [KeyboardLayout: [Character: String]] = [
        .ukrainian: ["и": "ы", "е": "ёэ", "ь": "ъ"],
        .russian: ["и": "і", "е": "є", "ы": "ї", "г": "ґ"],
    ]

    static func symbol(row: Int, index: Int, layout: KeyboardLayout, digits showsDigits: Bool) -> String? {
        guard (0...2).contains(row), row > 0 || showsDigits else { return nil }
        let symbols = Array(row == 0 ? digits : row == 1 ? shifted(layout) : rest(layout))
        return symbols.indices.contains(index) ? String(symbols[index]) : nil
    }

    /// Letters first where the language has accents of its own, the symbol first elsewhere.
    static func options(for letter: Character, layout: KeyboardLayout, symbol: String?) -> [String] {
        let accents = layout.alternatives(for: letter).map(String.init)
        let extra = (guests[layout]?[letter] ?? "").map(String.init)
        let near = symbol.flatMap { relatives[$0] }.map { $0.map(String.init) } ?? []
        return accents + [symbol].compactMap { $0 } + extra + near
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
