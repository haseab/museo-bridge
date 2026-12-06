import CoreAudio

@MainActor
enum SystemMicrophone {
    static func current() throws -> AudioDeviceID {
        var address = address()
        var device: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        guard status == noErr, device != kAudioObjectUnknown else {
            throw InputSwitchError("Could not read the Mac’s microphone (\(status)).")
        }
        return device
    }

    static func select(_ device: AudioDeviceID) throws {
        // Reject disappeared/output-only devices, including an unplugged old mic.
        var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &size) == noErr, size > 0 else {
            throw InputSwitchError("The microphone is no longer available. Choose an input in macOS Sound settings.")
        }
        var address = address()
        var device = device
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &device)
        guard status == noErr else { throw InputSwitchError("Could not switch the Mac’s microphone (\(status)).") }
    }

    private static func address() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
