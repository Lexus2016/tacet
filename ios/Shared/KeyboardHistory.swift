import Foundation

/// Undo and redo for the changes this keyboard makes (owner, 2026-12-30). iOS gives a keyboard no access to
/// the app's own undo, so the keyboard keeps its own list of what it removed and inserted. It lives in
/// memory only and never sees changes made by the app itself (paste, cut, drag).
/// Скасування й повернення змін, які робить ця клавіатура. iOS не дає клавіатурі доступу до скасування самого
/// застосунку, тож вона веде власний список вилученого й вставленого. Він живе лише в пам'яті й не бачить
/// змін, зроблених самим застосунком (вставлення, вирізання, перетягування).
struct KeyboardHistory {
    /// `whole` is a replacement of everything in the field; the keyboard walks it itself, step by step.
    /// `whole` — заміна всього тексту поля; клавіатура проходить її сама, крок за кроком.
    enum Kind { case typing, deleting, single, whole }

    struct Step: Equatable {
        var removed = ""
        var inserted = ""
        var kind = Kind.single
        /// The end of the text before the change; nil when it is not known.
        /// Кінець тексту перед місцем зміни; nil, якщо він невідомий.
        var context: String?
    }

    /// What to do with the field: erase this many characters before the caret, then insert.
    struct Move: Equatable {
        let erase: Int
        let insert: String
    }

    static let maximumSteps = 100
    static let maximumCharacters = 40_000
    static let contextLength = 24

    private(set) var undoSteps: [Step] = []
    private(set) var redoSteps: [Step] = []
    /// The next letter or deletion starts a step of its own. / Наступна літера чи стирання починає нову дію.
    private var sealed = false
    /// The last change may itself have emptied the field. / Остання зміна могла сама спорожнити поле.
    private(set) var mayHaveEmptiedField = false

    var canUndo: Bool { !undoSteps.isEmpty }
    var canRedo: Bool { !redoSteps.isEmpty }

    /// Called after a pause with the field as it is now. A field somebody else emptied was sent, so its
    /// text is forgotten; a caret that is no longer where the last step ended starts a new step.
    /// Викликається після паузи з поточним станом поля. Поле, яке спорожнив хтось інший, надіслано, тож його
    /// текст забуваємо; курсор, що вже не там, де закінчилася остання дія, починає нову.
    mutating func sync(before: String, hasText: Bool, pause: Duration = .zero) {
        if !hasText, !mayHaveEmptiedField { forgetSent(); return }
        guard let last = undoSteps.last else { return }
        switch last.kind {
        case .typing: if !before.hasSuffix(last.inserted) { sealed = true }
        case .deleting:
            // At the edge of a paragraph many apps show nothing before the caret: that alone does not mean
            // another place. Cutting here made one long deletion come back only in part (owner, 2026-12-31).
            // На межі абзацу багато застосунків нічого не показують перед курсором: саме це ще не інше місце.
            // Поділ тут призводив до того, що одне довге стирання поверталося лише частково.
            let now = String(before.suffix(Self.contextLength)), known = last.context ?? ""
            if now != known, (!now.isEmpty && !known.isEmpty) || pause > .seconds(2) { sealed = true }
        case .single, .whole: break
        }
    }
    /// The field looks empty, as after sending a message: the steps are forgotten, so that sent text never comes
    /// back. Whole-field steps stay, because they read the field before changing anything, and iOS reports an
    /// empty field at the end of a sentence too.
    /// Поле здається порожнім, як після надсилання: кроки забуваються, щоб надіслане не поверталося. Кроки з
    /// усім текстом лишаються, бо перед будь-якою зміною читають поле, а iOS повідомляє про порожнє поле й на
    /// кінці речення.
    mutating func forgetSent() {
        undoSteps.removeAll { $0.kind != .whole }
        redoSteps.removeAll { $0.kind != .whole }
        sealed = true
    }
    mutating func seal() { sealed = true }
    mutating func clear() { self = Self() }

    /// One typed word with its space, one run of deletions, or one replacement is one step.
    /// Одне набране слово з пробілом, одна серія стирань або одна заміна — це одна дія.
    mutating func record(_ step: Step) {
        guard step.removed != step.inserted else { return }
        redoSteps.removeAll()
        mayHaveEmptiedField = step.inserted.isEmpty
        if !sealed, let last = undoSteps.last, last.kind == step.kind {
            if step.kind == .typing, step.removed.isEmpty, step.inserted != "\n",
               last.inserted.last?.isWhitespace != true {
                undoSteps[undoSteps.count - 1].inserted += step.inserted
                trim()
                return
            }
            if step.kind == .deleting, step.inserted.isEmpty {
                undoSteps[undoSteps.count - 1].removed = step.removed + last.removed
                undoSteps[undoSteps.count - 1].context = step.context
                trim()
                return
            }
        }
        sealed = false
        undoSteps.append(step)
        trim()
    }

    private mutating func trim() {
        var size = undoSteps.reduce(0) { $0 + $1.removed.count + $1.inserted.count }
        while undoSteps.count > Self.maximumSteps || (size > Self.maximumCharacters && undoSteps.count > 1) {
            let oldest = undoSteps.removeFirst()
            size -= oldest.removed.count + oldest.inserted.count
        }
    }

    /// Nil when the text before the caret is not what the step left there: nothing may be changed then.
    /// Nil, якщо текст перед курсором не той, який лишила дія: тоді нічого змінювати не можна.
    mutating func undo(before: String, hasText: Bool) -> Move? {
        guard var step = undoSteps.last,
              let rest = Self.rest(of: before, ending: step.inserted, context: step.context, hasText: hasText) else { return nil }
        undoSteps.removeLast()
        if let known = rest.known { step.context = String(known.suffix(Self.contextLength)) }
        redoSteps.append(step)
        sealed = true
        mayHaveEmptiedField = step.removed.isEmpty
        return Move(erase: step.inserted.count, insert: step.removed)
    }

    mutating func redo(before: String, hasText: Bool) -> Move? {
        guard let step = redoSteps.last,
              Self.rest(of: before, ending: step.removed, context: step.context, hasText: hasText) != nil else { return nil }
        redoSteps.removeLast()
        undoSteps.append(step)
        sealed = true
        mayHaveEmptiedField = step.inserted.isEmpty
        return Move(erase: step.removed.count, insert: step.inserted)
    }

    /// Moves a whole-field step to the other list once the keyboard has replaced the text itself.
    /// Переносить дію з усім текстом до іншого списку, коли клавіатура вже сама замінила текст.
    mutating func moveWhole(back: Bool) {
        if back, let step = undoSteps.popLast() { redoSteps.append(step); mayHaveEmptiedField = step.removed.isEmpty }
        else if !back, let step = redoSteps.popLast() { undoSteps.append(step); mayHaveEmptiedField = step.inserted.isEmpty }
        sealed = true
    }

    /// Checks that `before` ends with `text` standing after `context`. Many apps expose only the current
    /// paragraph or sentence, so a longer text may show just its own end.
    /// Перевіряє, що `before` закінчується на `text`, перед яким стоїть `context`. Багато застосунків
    /// показують лише поточний абзац чи речення, тож довший текст може бути видно тільки з кінця.
    private static func rest(of before: String, ending text: String, context: String?,
                             hasText: Bool) -> (known: String?, Void)? {
        if before.hasSuffix(text) {
            let rest = String(before.dropLast(text.count))
            guard let context else { return (rest, ()) }
            if context.isEmpty { return rest.isEmpty ? (rest, ()) : nil }
            guard rest.hasSuffix(context) || (hasText && isVisibleEnd(rest, of: context)) else { return nil }
            return (rest, ())
        }
        return hasText && isVisibleEnd(before, of: text) ? (nil, ()) : nil
    }

    private static func isVisibleEnd(_ visible: String, of text: String) -> Bool {
        guard text.hasSuffix(visible) else { return false }
        let hidden = text.dropLast(visible.count)
        if hidden.last?.isNewline == true { return true }
        guard !visible.isEmpty, let end = hidden.last(where: { $0 != " " }) else { return false }
        return ".!?…".contains(end)
    }
}
