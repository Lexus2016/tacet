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

    /// Where the selection really lies in the text of the field: it starts and ends like what iOS showed and
    /// agrees with the text around it. Nil when it is not there, or could be in two places.
    /// Де виділене справді лежить у тексті поля: починається й закінчується так, як показала iOS, і
    /// узгоджується з текстом довкола. Nil, коли його там немає або воно може бути у двох місцях.
    static func locate(_ selected: String, before: String?, after: String?, in whole: String) -> Range<String.Index>? {
        func trimmed(_ value: Substring) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
        let text = trimmed(selected[...])
        guard !text.isEmpty else { return nil }
        // Whole as shown, or cut at any pair of spaces. / Ціле, як показано, або розрізане на будь-якій парі пробілів.
        var readings: [(head: String, tail: String?)] = [(text, nil)]
        var from = text.startIndex
        while let gap = text.range(of: "  ", range: from..<text.endIndex) {
            let head = trimmed(text[..<gap.lowerBound]), tail = trimmed(text[gap.upperBound...])
            if !head.isEmpty, !tail.isEmpty { readings.append((head, tail)) }
            from = text.index(after: gap.lowerBound)
        }
        // Empty around the selection means only «unknown»: a paragraph edge looks the same as the field's.
        // Порожньо довкола означає лише «невідомо»: край абзацу виглядає так само, як край поля.
        let lead = String((before ?? "").reversed().drop(while: \.isWhitespace).reversed())
        let trail = String((after ?? "").drop(while: \.isWhitespace))
        func places(_ part: String, from start: String.Index) -> [Range<String.Index>] {
            var found: [Range<String.Index>] = [], from = start
            while found.count < 50, let place = whole.range(of: part, options: .literal, range: from..<whole.endIndex) {
                found.append(place)
                from = whole.index(after: place.lowerBound)
            }
            return found
        }
        var result: Range<String.Index>?
        for reading in readings {
            for head in places(reading.head, from: whole.startIndex) {
                if !lead.isEmpty, !String(whole[..<head.lowerBound].reversed().drop(while: \.isWhitespace).reversed()).hasSuffix(lead) { continue }
                let endings = reading.tail.map { places($0, from: head.upperBound) } ?? [head]
                for ending in endings {
                    if !trail.isEmpty, !String(whole[ending.upperBound...].drop(while: \.isWhitespace)).hasPrefix(trail) { continue }
                    let found = head.lowerBound..<ending.upperBound
                    if let result, result != found { return nil }
                    result = found
                }
            }
        }
        return result
    }
}
