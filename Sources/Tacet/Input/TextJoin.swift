import Foundation

/// How inserted text meets the text already there. / Як вставлений текст стикується з наявним.
enum TextJoin {
    private static let opening = Set("([{«“„\"'’-–—/#@")
    private static let marks = Set(".,?!:;…)]}»”")

    /// Adds the space between a dictation and its neighbours: two dictations in a row used to stick together
    /// («Перше.Друге»). Chinese and Japanese put no spaces between words.
    /// Додає пробіл між диктуванням і сусіднім текстом: два диктування поспіль злипалися. Китайська і
    /// японська пробілів між словами не ставлять.
    static func joined(_ text: String, before: Character?, after: Character?, language: String?) -> String {
        guard let first = text.first, let last = text.last, language != "zh", language != "ja" else { return text }
        let lead = before.map { !$0.isWhitespace && !opening.contains($0) } == true && !first.isWhitespace && !marks.contains(first)
        let trail = after.map { $0.isLetter || $0.isNumber } == true && !last.isWhitespace
        return (lead ? " " : "") + text + (trail ? " " : "")
    }

    /// The model answers without the spaces and line breaks caught at the ends of a selection; they stay.
    /// Модель відповідає без пробілів і переносів, захоплених із країв виділення; вони лишаються.
    static func keepingEdges(of selection: String, in replacement: String) -> String {
        let core = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !core.isEmpty, selection.contains(where: { !$0.isWhitespace }) else { return replacement }
        return String(selection.prefix(while: \.isWhitespace)) + core
            + String(selection.reversed().prefix(while: \.isWhitespace).reversed())
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines) == b.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
