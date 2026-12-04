import CoreAudio

/// The system mute flag of the default input device. A screen recording (QuickTime) can leave it
/// set while the input volume looks normal; every app then records pure zeros.
/// Системний прапорець «без звуку» вхідного пристрою. Запис екрана (QuickTime) може залишити його
/// ввімкненим, хоча рівень входу виглядає нормально; тоді кожна програма записує суцільні нулі.
enum InputMute {
    /// Clears the mute flag on the default input device, on the main element and on each
    /// channel that has its own flag. Returns true when at least one flag was set and cleared.
    /// Знімає прапорець на вхідному пристрої за замовчуванням: на головному елементі та на кожному
    /// каналі з власним прапорцем. Повертає true, якщо хоча б один прапорець було знято.
    @discardableResult
    static func clearOnDefaultInput() -> Bool {
        guard let device = defaultInputDevice() else { return false }
        var cleared = false
        for element in [kAudioObjectPropertyElementMain] + channels(of: device) {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            guard AudioObjectHasProperty(device, &address) else { continue }
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr,
                  muted != 0 else { continue }
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr,
                  settable.boolValue else { continue }
            var off: UInt32 = 0
            if AudioObjectSetPropertyData(device, &address, 0, nil, size, &off) == noErr {
                cleared = true
            }
        }
        return cleared
    }

    private static func defaultInputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        )
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func channels(of device: AudioDeviceID) -> [AudioObjectPropertyElement] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let list = AudioBufferList.allocate(maximumBuffers: Int(size) / MemoryLayout<AudioBuffer>.stride + 1)
        defer { list.unsafeMutablePointer.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, list.unsafeMutablePointer) == noErr else {
            return []
        }
        let count = list.reduce(0) { $0 + Int($1.mNumberChannels) }
        return count > 0 ? (1...count).map { AudioObjectPropertyElement($0) } : []
    }
}
