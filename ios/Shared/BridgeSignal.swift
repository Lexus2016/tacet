import Foundation

/// A nudge between the keyboard and the app: «read the shared storage now». It carries no data. With it both
/// sides may look at the storage rarely while nothing happens, instead of six times a second (energy audit,
/// 2026-12-31). A lost nudge only means waiting for the next look.
/// Поштовх між клавіатурою й застосунком: «прочитай спільне сховище зараз». Даних не несе. Завдяки йому
/// обидві сторони в спокої дивляться у сховище зрідка, а не шість разів на секунду. Загублений поштовх
/// означає лише очікування наступного погляду.
final class BridgeSignal {
    enum Name: String { case command = "ua.rawira.tacet.ios.command", status = "ua.rawira.tacet.ios.status" }

    static func post(_ name: Name) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(name.rawValue as CFString), nil, nil, true)
    }

    private let action: @MainActor () -> Void

    init(_ name: Name, action: @escaping @MainActor () -> Void) {
        self.action = action
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(), { _, observer, _, _, _ in
            guard let observer else { return }
            let signal = Unmanaged<BridgeSignal>.fromOpaque(observer).takeUnretainedValue()
            let action = signal.action
            Task { @MainActor in action() }
        }, name.rawValue as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}

/// How often the idle keyboard looks around: often right after the user did something, rarely later.
/// Як часто клавіатура в спокої озирається: часто одразу після дії користувача, далі зрідка.
enum KeyboardIdlePace {
    static func interval(sinceActivity quiet: Duration, awaitsApp: Bool, inPlace: Bool) -> Duration {
        if awaitsApp { return .milliseconds(160) }
        if inPlace { return .milliseconds(500) }
        if quiet < .seconds(3) { return .milliseconds(200) }
        if quiet < .seconds(12) { return .milliseconds(500) }
        return quiet < .seconds(60) ? .seconds(1) : .seconds(2)
    }
}
