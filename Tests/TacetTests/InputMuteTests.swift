import CoreAudio
import XCTest
@testable import Tacet

final class InputMuteTests: XCTestCase {
    private func muteAddress() -> (AudioDeviceID, AudioObjectPropertyAddress)? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        var mute = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &mute),
              AudioObjectIsPropertySettable(device, &mute, &settable) == noErr, settable.boolValue else { return nil }
        return (device, mute)
    }

    private func setMute(_ value: UInt32, _ device: AudioDeviceID, _ address: AudioObjectPropertyAddress) {
        var address = address
        var value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    private func isMuted(_ device: AudioDeviceID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return value != 0
    }

    func testDictationClearsASystemInputMute() throws {
        guard let (device, address) = muteAddress() else {
            throw XCTSkip("No default input device with a settable mute flag")
        }
        let wasMuted = isMuted(device, address)
        defer { setMute(wasMuted ? 1 : 0, device, address) }

        setMute(1, device, address)
        XCTAssertTrue(isMuted(device, address))
        XCTAssertTrue(InputMute.clearOnDefaultInput())
        XCTAssertFalse(isMuted(device, address))
        // Nothing to clear the second time.
        // Удруге знімати нічого.
        XCTAssertFalse(InputMute.clearOnDefaultInput())
    }
}
