import AVFoundation
import CoreAudio
import AudioToolbox
import Foundation

struct OutputDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let uid: String
}

enum AudioDevices {
    static func virtualOutputs() -> [OutputDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            let name = string(id, kAudioObjectPropertyName)
            var transport: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport) == noErr,
                  transport == kAudioDeviceTransportTypeVirtual,
                  outputChannels(id) > 0 else { return nil }
            return OutputDevice(id: id, name: name, uid: string(id, kAudioDevicePropertyDeviceUID))
        }.sorted { $0.name < $1.name }
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                mElement: kAudioObjectPropertyElementMain)
        let value = UnsafeMutablePointer<CFString?>.allocate(capacity: 1)
        value.initialize(to: nil)
        defer { value.deinitialize(count: 1); value.deallocate() }
        var size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, value) == noErr else { return "" }
        return (value.pointee as String?) ?? ""
    }

    private static func outputChannels(_ id: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let memory = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { memory.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, memory) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(memory.assumingMemoryBound(to: AudioBufferList.self))
            .reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

/// Sends only to an explicitly selected virtual device. Never changes the system output
/// or falls back to speakers when a virtual device is removed.
final class AudioOutput {
    private var engine: AVAudioEngine?
    private var source: AVAudioSourceNode?
    private var stream: LiveAudioBuffer?
    private let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private var expectedDevice: AudioDeviceID?

    func start(device: OutputDevice) throws {
        stop()
        guard AudioDevices.virtualOutputs().contains(where: { $0.id == device.id && $0.uid == device.uid }) else {
            throw BridgeError("The selected virtual audio device is no longer available.")
        }
        let engine = AVAudioEngine()
        let output = engine.outputNode
        guard let unit = output.audioUnit else { throw BridgeError("Could not open the audio output unit.") }
        var id = device.id
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else { throw BridgeError("Could not select \(device.name) (\(status)).") }
        let stream = LiveAudioBuffer(capacity: 128_000)
        let source = Self.sourceNode(stream: stream, format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        self.engine = engine
        self.source = source
        self.stream = stream
        expectedDevice = device.id
    }

    static func sourceNode(stream: LiveAudioBuffer, format: AVAudioFormat) -> AVAudioSourceNode {
        return AVAudioSourceNode(format: format) { isSilence, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let first = buffers.first, let data = first.mData else { return noErr }
            let samples = data.assumingMemoryBound(to: Float.self)
            let consumed = stream.read(into: samples, frames: Int(frameCount))
            // Source format is noninterleaved mono. Mirror defensively if the
            // engine supplies additional buffers during format negotiation.
            for buffer in buffers.dropFirst() {
                buffer.mData?.copyMemory(from: data, byteCount: Int(frameCount) * MemoryLayout<Float>.size)
            }
            isSilence.pointee = ObjCBool(consumed == 0)
            return noErr
        }
    }

    var queuedSeconds: Double { stream?.queuedSeconds ?? 0 }

    func enqueue(_ samples: [Int16], gain: Float) throws {
        guard let engine, engine.isRunning, let stream else { throw BridgeError("Audio routing has stopped. Start it again.") }
        var current: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard let unit = engine.outputNode.audioUnit,
              AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &current, &size) == noErr,
              current == expectedDevice else {
            throw BridgeError("The audio output changed. Routing stopped to prevent audio reaching speakers.")
        }
        stream.append(samples, gain: gain)
    }

    func stop() {
        engine?.stop()
        source = nil
        engine = nil
        stream = nil
        expectedDevice = nil
    }
}

struct BridgeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
