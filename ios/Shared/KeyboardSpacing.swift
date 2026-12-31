import Foundation

/// Spaces around punctuation, so that nobody types them by hand (owner, 2026-12-31).
/// Пробіли довкола розділових знаків, щоб їх не набирали вручну.
enum KeyboardSpacing {
    struct Plan: Equatable {
        /// Spaces before the caret to take away first. / Скільки пробілів перед курсором спершу прибрати.
        var erase = 0
        var insert: String
        /// The text now ends with a space the user did not type. / Текст закінчується пробілом, якого користувач не набирав.
        var addsSpace = false
    }

    private static let spaced: Set<Character> = [",", ".", "?", "!", ":", ";", "…"]
    private static let closing: Set<Character> = [")", "]", "}", "»", "”"]
    private static let straight: Set<Character> = ["\"", "“"]
    private static let opening: Set<Character> = ["(", "[", "{", "«", "“", "„", "\"", "'", "’", "-", "–", "—", "/", "#", "@"]

    static func handles(_ text: String) -> Bool {
        guard text.count == 1, let mark = text.first else { return false }
        return spaced.contains(mark) || closing.contains(mark) || straight.contains(mark)
    }

    /// `automatic`: the space before the caret was added by the keyboard. `spacedMarks`: French writes a space
    /// before ? ! : ; itself.
    /// `automatic`: пробіл перед курсором додала клавіатура. `spacedMarks`: французька сама ставить пробіл
    /// перед ? ! : ;
    static func plan(for text: String, before: String, after: String, automatic: Bool, spacedMarks: Bool = false) -> Plan {
        guard handles(text), let mark = text.first else { return .init(insert: text) }
        var base = Substring(before)
        var plan = Plan(insert: text)
        func trim() { base = base.dropLast(); plan.erase = 1 }
        if automatic, base.last == " " {
            // An odd number of the same quotes means one is open and this one closes it.
            // Непарна кількість однакових лапок означає, що одні відкриті, а ці їх закривають.
            if !straight.contains(mark) || base.filter({ $0 == mark }).count % 2 == 1 { trim() }
        } else if [",", "?", "!"].contains(mark), !(spacedMarks && mark != ","), base.last == " ",
                  let word = base.dropLast().last, word.isLetter || word.isNumber || closing.contains(word) {
            // «слово ,» is a slip in every language but French. / «слово ,» — одруківка в кожній мові, крім французької.
            trim()
        }
        guard spaced.contains(mark), let last = base.last else { return plan }
        let token = base.reversed().prefix { !$0.isWhitespace }.reversed()
        // Addresses: name@site.com, www.site.com, https://. / Адреси.
        let word = String(token).lowercased()
        if word.contains("@") || word.contains("/") || word.hasPrefix("www") || (mark == ":" && word.hasPrefix("http")) { return plan }
        let french = spacedMarks && mark != "," && mark != "." && last == " "
        let fits = french || last.isLetter || closing.contains(last) || straight.contains(last) || last == "%" || spaced.contains(last)
            // 3.14, 12:30 and 1,5 go on with a digit. / 3.14, 12:30 та 1,5 продовжуються цифрою.
            || (last.isNumber && (mark == "?" || mark == "!" || mark == ";"))
        // A mark with nothing before it opens something: .5, :), ... / Знак, перед яким нічого немає, щось починає.
        let startsWithMarks = token.allSatisfy { spaced.contains($0) }
        if fits, french || !(startsWithMarks && token.count < 3), after.first.map({ $0.isLetter || $0.isNumber || opening.contains($0) }) ?? true {
            plan.insert += " "
            plan.addsSpace = true
        }
        return plan
    }

    /// Dictated text never sticks to what is around it. / Продиктований текст ніколи не злипається з сусіднім.
    static func joined(_ text: String, before: String, after: String) -> String {
        guard let first = text.first, let last = text.last else { return text }
        let lead = before.last.map { !$0.isWhitespace && !opening.contains($0) } == true
            && !first.isWhitespace && !spaced.contains(first) && !closing.contains(first)
        let trail = after.first.map { $0.isLetter || $0.isNumber } == true && !last.isWhitespace
        return (lead ? " " : "") + text + (trail ? " " : "")
    }

    /// «слово - слово»: the hyphen between words is a dash. Not at the start of a line (a list), not between
    /// numbers (a minus). / Дефіс між словами — це тире. Не на початку рядка (список) і не між числами (мінус).
    static func isDash(_ before: String) -> Bool {
        guard before.hasSuffix(" -"), let word = before.dropLast(2).last else { return false }
        return word.isLetter || closing.contains(word) || straight.contains(word) || ",.?!…%".contains(word)
    }

    /// The selected text in the quotes or brackets just typed; nil when the key is neither. Spaces caught at
    /// the ends of the selection stay outside.
    /// Виділений текст у щойно набраних лапках чи дужках; nil, якщо це не вони. Пробіли, захоплені з країв
    /// виділення, лишаються зовні.
    static func wrapped(_ selection: String, in mark: String, layout: KeyboardLayout) -> String? {
        let pairs: [String: (String, String)] = [
            "(": ("(", ")"), ")": ("(", ")"), "[": ("[", "]"), "]": ("[", "]"), "{": ("{", "}"), "}": ("{", "}"),
            "«": ("«", "»"), "»": ("«", "»"), "“": ("“", "”"), "”": ("“", "”"), "\"": ("\"", "\""), "'": ("'", "'"),
            "„": ("„", layout == .polish ? "”" : "“"),
        ]
        guard let (left, right) = pairs[mark] else { return nil }
        let start = selection.prefix(while: \.isWhitespace)
        let core = selection.dropFirst(start.count)
        let end = String(core.reversed().prefix(while: \.isWhitespace).reversed())
        guard !core.isEmpty else { return nil }
        return start + left + core.dropLast(end.count) + right + end
    }

    /// «ПРивіт» → «Привіт»: Shift held a moment too long. / Shift утримано на мить довше.
    static func withoutDoubleCapital(_ word: String) -> String? {
        let letters = Array(word)
        guard letters.count >= 4, letters.allSatisfy(\.isLetter), letters[0].isUppercase, letters[1].isUppercase,
              letters[2...].allSatisfy(\.isLowercase) else { return nil }
        return String(letters[0]) + letters[1].lowercased() + String(letters[2...])
    }
}
