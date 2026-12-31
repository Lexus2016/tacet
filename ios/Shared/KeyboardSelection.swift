import Foundation

/// iOS hands a keyboard only the start and the end of a long selection: the first sentence or line, two
/// spaces, the last one. Replacing the selection with anything made from that loses the middle (owner,
/// 2026-12-31: a translation kept the first sentence only).
/// iOS віддає клавіатурі з довгого виділення лише початок і кінець: перше речення чи рядок, два пробіли,
/// останнє. Замінивши виділене тим, що з цього зроблено, ми губили середину.
enum KeyboardSelection {
    private static let ends = Set(".!?…।。！？")
    private static let wideEnds = Set("。！？")
    private static let closing = Set("\"'»”’)]}」』）")

    /// False only for a selection that is surely whole: a cut one always holds two sentences or lines.
    /// Хибне лише для виділення, яке напевно ціле: обрізане завжди містить два речення чи рядки.
    static func mayBeCut(_ selection: String) -> Bool {
        let text = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("  ") || text.contains(where: \.isNewline) { return true }
        var end: Character?
        for character in text {
            if ends.contains(character) {
                end = character
            } else if let mark = end, !closing.contains(character) {
                if character.isWhitespace || wideEnds.contains(mark) { return true }
                end = nil
            }
        }
        return false
    }

    /// Whether `full` is the text iOS showed the start and the end of. Spaces and line breaks are not compared.
    /// Чи є `full` тим текстом, початок і кінець якого показала iOS. Пробіли й переноси не порівнюються.
    static func isWhole(_ full: String, of shown: String) -> Bool {
        func bare(_ value: Substring) -> String { String(value.filter { !$0.isWhitespace }) }
        let whole = bare(full[...])
        if whole == bare(shown[...]) { return true }
        var from = shown.startIndex
        while let gap = shown.range(of: "  ", range: from..<shown.endIndex) {
            let head = bare(shown[..<gap.lowerBound]), tail = bare(shown[gap.upperBound...])
            if !head.isEmpty, !tail.isEmpty, whole.count >= head.count + tail.count, whole.hasPrefix(head), whole.hasSuffix(tail) {
                return true
            }
            from = shown.index(after: gap.lowerBound)
        }
        return false
    }

    /// The answer keeps the spaces and line breaks caught at the ends of the selection.
    /// Відповідь зберігає пробіли й переноси, захоплені з країв виділення.
    static func keepingEdges(of selection: String, in replacement: String) -> String {
        let core = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !core.isEmpty, selection.contains(where: { !$0.isWhitespace }) else { return replacement }
        return String(selection.prefix(while: \.isWhitespace)) + core
            + String(selection.reversed().prefix(while: \.isWhitespace).reversed())
    }
}
