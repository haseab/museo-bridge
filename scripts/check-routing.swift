import AVFoundation

func checkEqual<T: Equatable>(_ lhs: T, _ rhs: T) { precondition(lhs == rhs, "Expected \(rhs), got \(lhs)") }
func checkTrue(_ value: Bool) { precondition(value) }

@main
struct RoutingChecks {
    static func main() throws {
        let checks = RoutingChecks()
        checks.testSilenceBetweenHoldsThenNewSpeech()
        checks.testOverflowKeepsRecentAudioAndContinues()
        try checks.testSourceRendersAtBlackHoleRateWithoutCompletionCallbacks()
        print("Routing checks passed: repeated holds, idle silence, overflow recovery, 120s at 48k stereo.")
    }
    func testSilenceBetweenHoldsThenNewSpeech() {
        let stream = LiveAudioBuffer()
        var output = [Float](repeating: -1, count: 160)
        for _ in 0..<12_000 { // two minutes, including repeated idle gaps
            stream.append([Int16](repeating: 8192, count: 160), gain: 2)
            output.withUnsafeMutableBufferPointer { checkEqual(stream.read(into: $0.baseAddress!, frames: 160), 160) }
            checkEqual(output[0], 0.5)
            output.withUnsafeMutableBufferPointer { checkEqual(stream.read(into: $0.baseAddress!, frames: 160), 0) }
            checkTrue(output.allSatisfy { $0 == 0 })
        }
    }

    func testOverflowKeepsRecentAudioAndContinues() {
        let stream = LiveAudioBuffer(capacity: 8, recoveryFrames: 4)
        stream.append([1, 2, 3, 4, 5, 6], gain: 1)
        stream.append([7, 8, 9, 10, 11], gain: 1)
        var output = [Float](repeating: 0, count: 8)
        output.withUnsafeMutableBufferPointer { checkEqual(stream.read(into: $0.baseAddress!, frames: 8), 4) }
        checkEqual(output, [8, 9, 10, 11, 0, 0, 0, 0].map { Float($0) / 32768 })
        stream.append([12, 13], gain: 1)
        output.withUnsafeMutableBufferPointer { checkEqual(stream.read(into: $0.baseAddress!, frames: 8), 2) }
        checkEqual(output[0], Float(12) / 32768)
    }

    func testSourceRendersAtBlackHoleRateWithoutCompletionCallbacks() throws {
        let stream = LiveAudioBuffer()
        let engine = AVAudioEngine()
        let input = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let output = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let source = AudioOutput.sourceNode(stream: stream, format: input)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: input)
        try engine.enableManualRenderingMode(.offline, format: output, maximumFrameCount: 480)
        try engine.start()
        defer { engine.stop() }
        let buffer = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 480)!
        var audible = 0
        for tick in 0..<12_000 { // 120 seconds at 48k stereo; idle every other second
            if tick % 200 < 100 { stream.append([Int16](repeating: 8192, count: 160), gain: 1) }
            checkEqual(try engine.renderOffline(480, to: buffer), .success)
            if (0..<Int(buffer.frameLength)).contains(where: { abs(buffer.floatChannelData![0][$0]) > 0.01 }) { audible += 1 }
        }
        checkTrue(audible > 5_000)
        checkTrue(audible < 7_000)
    }
}
