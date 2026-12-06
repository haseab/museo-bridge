import Foundation

/// A bounded live stream. The device pulls at its own clock, including silence
/// between holds; no playback-completion callbacks are needed to reclaim space.
final class LiveAudioBuffer {
    private let lock = NSLock()
    private var storage: [Float]
    private var readIndex = 0
    private var count = 0
    private let recoveryFrames: Int

    init(capacity: Int = 32_000, recoveryFrames: Int = 4_000) {
        precondition(capacity > 0 && recoveryFrames > 0 && recoveryFrames <= capacity)
        storage = [Float](repeating: 0, count: capacity)
        self.recoveryFrames = recoveryFrames
    }

    /// Bluetooth can deliver bursts after a stall. Keep the newest quarter-second
    /// if the queue overflows instead of terminating routing or accumulating delay.
    func append(_ samples: [Int16], gain: Float) {
        guard !samples.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var incoming = samples[...]
        if count + incoming.count > storage.count {
            let keepIncoming = min(incoming.count, recoveryFrames)
            incoming = incoming.suffix(keepIncoming)
            let keepOld = min(count, recoveryFrames - keepIncoming)
            readIndex = (readIndex + count - keepOld) % storage.count
            count = keepOld
        }
        for sample in incoming {
            storage[(readIndex + count) % storage.count] = max(-1, min(1, Float(sample) / 32768 * gain))
            count += 1
        }
    }

    var queuedSeconds: Double {
        lock.lock()
        defer { lock.unlock() }
        return Double(count) / 16_000
    }

    /// The audio thread never waits for the producer. An underrun renders silence.
    @discardableResult
    func read(into destination: UnsafeMutablePointer<Float>, frames: Int) -> Int {
        destination.update(repeating: 0, count: frames)
        guard lock.try() else { return 0 }
        defer { lock.unlock() }
        let available = min(frames, count)
        for i in 0..<available { destination[i] = storage[(readIndex + i) % storage.count] }
        readIndex = (readIndex + available) % storage.count
        count -= available
        return available
    }
}
