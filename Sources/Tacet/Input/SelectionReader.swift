import AppKit
import ApplicationServices
import UniformTypeIdentifiers

@MainActor
enum SelectionReader {
    private static let sublimeID = "com.sublimetext.4"
    // AppKit maps the legacy pasteboard name to a public.data-conforming type.
    // AppKit зіставляє стару назву формату буфера з типом, що відповідає public.data.
    static let sublimeMetadata = UTType(tag: "sublime-text-extra", tagClass: .init(rawValue: "com.apple.nspboard-type"),
                                       conformingTo: .data).map { NSPasteboard.PasteboardType($0.identifier) }

    enum Selection: Equatable {
        case none
        case text(String, range: CFRange?)
        case unreadable

        static func == (lhs: Selection, rhs: Selection) -> Bool {
            switch (lhs, rhs) {
            case (.none, .none), (.unreadable, .unreadable):
                return true
            case let (.text(a, aRange), .text(b, bRange)):
                return a == b && aRange?.location == bRange?.location && aRange?.length == bRange?.length
            default:
                return false
            }
        }
    }

    @MainActor
    struct Focus {
        let application: NSRunningApplication
        let window: AXUIElement?
        let element: AXUIElement?

        init?(for target: NSRunningApplication? = nil) {
            guard let front = NSWorkspace.shared.frontmostApplication,
                  target == nil || target?.processIdentifier == front.processIdentifier else { return nil }
            application = front
            if AXIsProcessTrusted() {
                let app = AXUIElementCreateApplication(front.processIdentifier)
                AXUIElementSetMessagingTimeout(app, 0.25)
                window = SelectionReader.element(of: app, attribute: kAXFocusedWindowAttribute)
                element = SelectionReader.element(of: app, attribute: kAXFocusedUIElementAttribute)
            } else {
                window = nil
                element = nil
            }
        }

        var isCurrent: Bool {
            guard !application.isTerminated, let current = Focus(),
                  current.application.processIdentifier == application.processIdentifier else { return false }
            return window == current.window && element == current.element
        }
    }

    /// Bounds every Accessibility question: a frozen app must not freeze dictation for the default six seconds.
    /// Обмежує кожен запит Accessibility: завислий застосунок не має заморожувати диктування на типові шість секунд.
    static func limitWaiting() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
    }

    /// Whether text became selected since the dictation began. Asks Accessibility only: an app that
    /// does not answer was already checked with Copy at the start, and doing it again would delay
    /// every insertion by half a second.
    /// Чи з'явилося виділення від початку диктування. Питаємо лише Accessibility: застосунок, який
    /// не відповідає, уже перевірено копіюванням на початку, а повтор затримував би кожне вставлення
    /// на пів секунди.
    static func hasNewSelection(in focus: Focus) -> Bool {
        guard let element = focus.element else { return false }
        if let range = selectedRange(element) { return range.length > 0 }
        return (value(of: element, attribute: kAXSelectedTextAttribute) as? String)?.isEmpty == false
    }

    static func read(in focus: Focus) async -> Selection {
        guard AXIsProcessTrusted(), focus.isCurrent else { return .unreadable }
        let range = focus.element.flatMap(selectedRange)
        if range?.length == 0 { return .none }

        if let element = focus.element,
           let text = value(of: element, attribute: kAXSelectedTextAttribute) as? String {
            if !text.isEmpty { return .text(text, range: range) }
            if range == nil { return .none }
        }

        // Some editors provide a selection only through their Copy command.
        // Деякі редактори віддають виділення лише через команду копіювання.
        let appID = focus.application.bundleIdentifier
        let copied = await TemporaryClipboard.readSelection(on: .general, metadataType: appID == sublimeID ? sublimeMetadata : nil) {
            focus.isCurrent && TextInserter.sendKey(0x08, command: true, to: focus.application)
        }
        guard focus.isCurrent else { return .unreadable }
        switch copied {
        case .text(let text, let metadata):
            return copiedSelection(text, appID: appID, range: range, metadata: metadata)
        case .unchanged: return range == nil ? .none : .unreadable
        case .unavailable: return .unreadable
        }
    }

    static func copiedSelection(_ text: String, appID: String?, range: CFRange?, metadata: Data?) -> Selection {
        // Sublime's clipboard version 3 marks implicit line copies with byte 4.
        // У версії 3 формату буфера Sublime байт 4 позначає автоматичне копіювання рядка.
        if appID == sublimeID, range == nil, let metadata, metadata.count >= 9,
           metadata.prefix(4).elementsEqual([3, 0, 0, 0]), let flag = metadata.dropFirst(4).first {
            if flag == 1 { return .none }
            if flag == 0 { return .text(text, range: nil) }
        }
        if mayBeSublimeLineCopy(text, appID: appID, range: range) { return .unreadable }
        return .text(text, range: range)
    }

    static func mayBeSublimeLineCopy(_ text: String, appID: String?, range: CFRange?) -> Bool {
        // Sublime copies a whole line with a trailing newline even when nothing is selected.
        // Sublime копіює рядок із переносом навіть за відсутності виділення.
        guard appID == sublimeID, range == nil, text.last?.isNewline == true else { return false }
        return !text.dropLast().contains(where: \.isNewline)
    }

    /// The characters on both sides of the caret; nil when the app does not say or text is selected.
    /// Символи обабіч курсора; nil, якщо застосунок не каже або текст виділено.
    static func neighbours(in focus: Focus) -> (before: Character?, after: Character?)? {
        guard let element = focus.element, let range = selectedRange(element), range.length == 0, range.location >= 0 else { return nil }
        // Two units hold a whole emoji. / Дві одиниці вміщують цілий емодзі.
        let back = min(2, range.location)
        let before = back == 0 ? "" : text(of: element, in: CFRange(location: range.location - back, length: back))
        guard let before else { return nil }
        let after = text(of: element, in: CFRange(location: range.location, length: 1)) ?? ""
        return (before.last, after.first)
    }

    private static func text(of element: AXUIElement, in range: CFRange) -> String? {
        var range = range
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &result) == .success else { return nil }
        return result as? String
    }

    /// In a terminal «select all» takes the whole output, not the line being typed.
    /// У терміналі «вибрати все» захоплює весь вивід, а не рядок, який набирають.
    private static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper",
    ]

    /// Selects everything in the focused text field; nil when the focus is not in one.
    /// Виділяє все в текстовому полі; nil, якщо фокус не в ньому.
    static func selectAll(in focus: Focus) async -> Selection? {
        guard let element = focus.element, focus.isCurrent,
              let role = value(of: element, attribute: kAXRoleAttribute) as? String,
              [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
              value(of: element, attribute: kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              !terminals.contains(focus.application.bundleIdentifier ?? ""),
              TextInserter.sendKey(0x00, command: true, to: focus.application) else { return nil }
        var selection = Selection.none
        for pause in [80, 160, 320] {
            try? await Task.sleep(for: .milliseconds(pause))
            selection = await read(in: focus)
            if case .text = selection { break }
        }
        return selection
    }

    static func caret(in focus: Focus) -> CFRange? { focus.element.flatMap(selectedRange) }

    /// Puts the caret back after a «select all» that led to nothing.
    /// Повертає курсор після «вибрати все», яке ні до чого не привело.
    static func restore(_ caret: CFRange?, from selection: Selection, in focus: Focus) async {
        // Only while our own selection is still there: the user may have clicked or typed meanwhile.
        // Лише доки там наше виділення: користувач міг тим часом клацнути чи набрати щось.
        guard selection != .none, await read(in: focus) == selection, focus.isCurrent else { return }
        if var caret, let element = focus.element, let value = AXValueCreate(.cfRange, &caret),
           AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success { return }
        // The right arrow drops the selection. / Стрілка вправо знімає виділення.
        _ = TextInserter.sendKey(0x7C, to: focus.application)
    }

    private static func selectedRange(_ element: AXUIElement) -> CFRange? {
        guard let value = value(of: element, attribute: kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
    }

    private static func element(of app: AXUIElement, attribute: String) -> AXUIElement? {
        guard let value = value(of: app, attribute: attribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func value(of element: AXUIElement, attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else {
            return nil
        }
        return result
    }
}
