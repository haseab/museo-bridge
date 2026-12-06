import Foundation

/// Keeps the output engine absent while macOS changes the default input.
/// RingDictation buffers speech until this startup completes, then drains it
/// before calling finish().
@MainActor
final class RecordingRoute {
    let selectInput: () throws -> Void
    let restoreInput: () throws -> Void
    let startCapture: () async throws -> Void
    let stopCapture: () async throws -> Void
    let startOutput: () throws -> Void
    let stopOutput: () -> Void
    private var captureStarted = false

    init(selectInput: @escaping () throws -> Void, restoreInput: @escaping () throws -> Void,
         startCapture: @escaping () async throws -> Void, stopCapture: @escaping () async throws -> Void,
         startOutput: @escaping () throws -> Void, stopOutput: @escaping () -> Void) {
        self.selectInput = selectInput
        self.restoreInput = restoreInput
        self.startCapture = startCapture
        self.stopCapture = stopCapture
        self.startOutput = startOutput
        self.stopOutput = stopOutput
    }

    func begin() async throws {
        stopOutput()
        do {
            try restoreInput()
            try selectInput()
            // Capture startup includes the existing microphone warm-up. This
            // lets the input change settle before a fresh output engine exists.
            try await startCapture()
            captureStarted = true
            try startOutput()
            NSLog("Museo Bridge: ring input selected; recording route ready")
        } catch {
            let startError = error
            do { try await finish() }
            catch { throw InputSwitchError("\(startError.localizedDescription) Cleanup failed: \(error.localizedDescription)") }
            throw startError
        }
    }

    func finish() async throws {
        var stopError: Error?
        if captureStarted {
            captureStarted = false
            do { try await stopCapture() } catch { stopError = error }
        }
        // Never restore the default mic with the output engine still alive.
        stopOutput()
        try restoreInput()
        NSLog("Museo Bridge: recording route stopped; previous input restored")
        if let stopError { throw stopError }
    }
}
