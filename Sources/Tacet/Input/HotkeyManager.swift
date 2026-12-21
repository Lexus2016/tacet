import AppKit
import Carbon.HIToolbox
import Foundation

/// Carbon hotkeys work without Accessibility permission and deliver both press
/// and release, which is what push-to-talk needs.
final class HotkeyManager {
    private static let signature: OSType = 0x5441_4354
    private let identifier: UInt32
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// Called when a modifier-only press turned out to be a normal shortcut
    /// (another key was pressed while the modifier was held).
    var onCancel: (() -> Void)?
    var togglesOnModifierRelease: (() -> Bool)?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private(set) var isRegistered = false

    private var modifierMonitor: Any?
    /// A global monitor never sees events while Tacet itself is the active app, so the same
    /// handler also listens locally. Without it the key does nothing inside Tacet's own windows.
    /// Глобальний монітор не отримує подій, поки активний сам Tacet, тож той самий обробник
    /// слухає й локально. Без цього клавіша нічого не робить у власних вікнах Tacet.
    private var localModifierMonitor: Any?
    /// Another key this soon after the start means a shortcut such as Command-C. Later it is a stray
    /// touch: words already spoken are worth more than guessing, so the recording goes on.
    /// Інша клавіша невдовзі після початку означає скорочення на кшталт Command-C. Пізніше це
    /// випадковий дотик: уже сказане цінніше за здогад, тож запис триває.
    static let shortcutWindow: TimeInterval = 0.8
    /// In toggle mode only a tap counts; a modifier held longer was meant for something else.
    /// У режимі перемикання рахується лише короткий дотик; довше утримання призначене для іншого.
    static let longestTap: TimeInterval = 1.0

    private var modifierMask: NSEvent.ModifierFlags = []
    private var modifierKeyCode: Int = 0
    private var modifierDown = false
    private var modifierStarted = false
    private var modifierSawKey = false
    private var modifierPressedKeyCode: UInt16?
    private var modifierPressedAt: TimeInterval = 0
    private var modifierStartedAt: TimeInterval = 0
    private var pendingPress: DispatchWorkItem?

    init(identifier: UInt32 = 1) {
        self.identifier = identifier
    }

    deinit {
        unregister()
    }

    // MARK: Modifier-only

    /// A lone modifier cannot be a Carbon hotkey: it produces flagsChanged, not
    /// a key press. The monitor waits a moment before starting, so Command-C
    /// does not flash a recording.
    @discardableResult
    func registerModifierOnly(_ mask: NSEvent.ModifierFlags, keyCode: Int = 0) -> Bool {
        unregister()
        watch(mask, keyCode: keyCode)

        guard AXIsProcessTrusted() else {
            NSLog("Tacet: modifier-only hotkey needs Accessibility")
            return false
        }

        // Clicks count as well: Command-click must not start a dictation.
        // Клацання теж враховуємо: Command із клацанням не має починати диктування.
        let events: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        modifierMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            self?.handleModifierEvent(event)
        }
        localModifierMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            self?.handleModifierEvent(event)
            return event
        }

        isRegistered = modifierMonitor != nil
        return isRegistered
    }

    func watch(_ mask: NSEvent.ModifierFlags, keyCode: Int) {
        modifierMask = mask
        modifierKeyCode = keyCode
    }

    private func handleModifierEvent(_ event: NSEvent) {
        let code = event.type == .flagsChanged || event.type == .keyDown ? event.keyCode : 0
        handleModifierEvent(event.type, keyCode: code, flags: event.modifierFlags,
                            at: ProcessInfo.processInfo.systemUptime)
    }

    /// The state machine on plain values, so tests can replay key sequences.
    /// Автомат станів на простих значеннях, щоб тести могли відтворювати послідовності клавіш.
    func handleModifierEvent(_ type: NSEvent.EventType, keyCode: UInt16, flags: NSEvent.ModifierFlags, at now: TimeInterval) {
        let relevant = flags.intersection([.command, .option, .control, .shift])

        switch type {
        case .flagsChanged:
            let isDown = relevant == modifierMask
                && (modifierKeyCode == 0 || Int(keyCode) == modifierKeyCode)

            if isDown, !modifierDown {
                modifierDown = true
                modifierPressedKeyCode = keyCode
                modifierPressedAt = now
                modifierStarted = false
                modifierSawKey = false

                if togglesOnModifierRelease?() != true {
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, self.modifierDown, !self.modifierSawKey else { return }
                        self.modifierStarted = true
                        self.modifierStartedAt = ProcessInfo.processInfo.systemUptime
                        self.onPress?()
                    }
                    pendingPress = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
                }
            } else if modifierDown, keyCode == modifierPressedKeyCode {
                // A second event from the same key is its release, even while the other key of the
                // same kind is still held. / Друга подія від тієї самої клавіші — це її відпускання,
                // навіть якщо парну клавішу ще тримають.
                modifierDown = false
                modifierPressedKeyCode = nil
                pendingPress?.cancel()
                pendingPress = nil

                if modifierStarted {
                    modifierStarted = false
                    onRelease?()
                } else if !modifierSawKey, now - modifierPressedAt <= Self.longestTap, togglesOnModifierRelease?() == true {
                    onPress?()
                }
            } else if modifierDown, relevant != modifierMask {
                cancelModifierShortcut(at: now)
            }

        case .keyDown:
            guard modifierDown else { return }
            cancelModifierShortcut(at: now)

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // Once recording, a click only places the cursor. / Коли запис уже йде, клацання лише ставить курсор.
            guard modifierDown, !modifierStarted else { return }
            cancelModifierShortcut(at: now)

        default:
            break
        }
    }

    private func cancelModifierShortcut(at now: TimeInterval) {
        modifierSawKey = true
        pendingPress?.cancel()
        pendingPress = nil

        if modifierStarted, now - modifierStartedAt <= Self.shortcutWindow {
            modifierStarted = false
            onCancel?()
        }
    }

    // MARK: Carbon

    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32) -> Bool {
        unregister()

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]

        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(context).takeUnretainedValue()
                var received = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &received) == noErr,
                      received.signature == HotkeyManager.signature, received.id == manager.identifier
                else { return OSStatus(eventNotHandledErr) }
                let kind = GetEventKind(event)
                DispatchQueue.main.async {
                    if kind == UInt32(kEventHotKeyPressed) {
                        manager.onPress?()
                    } else if kind == UInt32(kEventHotKeyReleased) {
                        manager.onRelease?()
                    }
                }
                return noErr
            },
            eventTypes.count,
            &eventTypes,
            context,
            &handlerRef
        )

        guard status == noErr else {
            NSLog("Tacet: hotkey event handler failed (\(status))")
            return false
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: identifier)
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        isRegistered = registerStatus == noErr
        if !isRegistered {
            NSLog("Tacet: hotkey registration failed (\(registerStatus)); it is probably taken")
        }
        return isRegistered
    }

    func unregister() {
        pendingPress?.cancel()
        pendingPress = nil
        modifierDown = false
        modifierPressedKeyCode = nil
        modifierStarted = false

        if let modifierMonitor {
            NSEvent.removeMonitor(modifierMonitor)
            self.modifierMonitor = nil
        }
        if let localModifierMonitor {
            NSEvent.removeMonitor(localModifierMonitor)
            self.localModifierMonitor = nil
        }
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        isRegistered = false
    }
}

/// Presets instead of a full shortcut recorder: a few well-known combinations
/// cover dictation, and a recorder is a feature the lite app does not need.
enum HotkeyPreset: String, CaseIterable, Identifiable {
    case controlOptionSpace
    case optionSpace
    case commandShiftSpace
    case controlShiftSpace
    case commandOptionSpace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .controlOptionSpace: return "⌃⌥ Space"
        case .optionSpace: return "⌥ Space"
        case .commandShiftSpace: return "⌘⇧ Space"
        case .controlShiftSpace: return "⌃⇧ Space"
        case .commandOptionSpace: return "⌘⌥ Space"
        }
    }

    var keyCode: UInt32 { UInt32(kVK_Space) }

    var modifiers: UInt32 {
        switch self {
        case .controlOptionSpace: return UInt32(controlKey | optionKey)
        case .optionSpace: return UInt32(optionKey)
        case .commandShiftSpace: return UInt32(cmdKey | shiftKey)
        case .controlShiftSpace: return UInt32(controlKey | shiftKey)
        case .commandOptionSpace: return UInt32(cmdKey | optionKey)
        }
    }

    static func matching(keyCode: Int, modifiers: Int) -> HotkeyPreset? {
        allCases.first { Int($0.keyCode) == keyCode && Int($0.modifiers) == modifiers }
    }
}
