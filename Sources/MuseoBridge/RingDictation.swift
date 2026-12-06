import Foundation

/// Serializes one ring hold with one Superwhisper start/stop pair. Audio waits
/// here until the app has been opened and given a short capture warm-up period.
@MainActor
final class RingDictation {
    private final class Session {
        var held = true
        var ready = false
        var aborted = false
        var stopping = false
        var pending: [Int16] = []
        var finishTask: Task<Void, Never>?
    }
    private var session: Session?
    var isActive: Bool { session != nil }
    var onStatus: (String?) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }
    private let startRecording: () async throws -> Void
    private let stopRecording: () async throws -> Void
    private let output: ([Int16]) throws -> Void
    private let queuedSeconds: () -> Double

    init(start: @escaping () async throws -> Void, stop: @escaping () async throws -> Void,
         output: @escaping ([Int16]) throws -> Void, queuedSeconds: @escaping () -> Double) {
        self.startRecording = start
        self.stopRecording = stop
        self.output = output
        self.queuedSeconds = queuedSeconds
    }

    func begin() {
        if let session {
            guard !session.aborted && !session.stopping else {
                onError("Superwhisper is finishing the previous hold. Release and try again.")
                return
            }
            session.held = true
            session.finishTask?.cancel()
            return
        }
        let current = Session()
        session = current
        onStatus("Starting Superwhisper…")
        Task {
            do {
                try await startRecording()
                current.ready = true
                if current.aborted { finish(current, drain: false); return }
                try output(current.pending)
                current.pending.removeAll(keepingCapacity: false)
                onStatus("Recording with Superwhisper")
                if !current.held { finish(current) }
            } catch {
                onError("Could not start Superwhisper: \(error.localizedDescription)")
                current.aborted = true
                if current.ready { finish(current, drain: false) }
                else if session === current { session = nil; onStatus(nil) }
            }
        }
    }

    func append(_ samples: [Int16]) {
        guard let current = session, !current.aborted, !current.stopping else { return }
        if current.ready {
            do { try output(samples) }
            catch { onError(error.localizedDescription); abort() }
        } else {
            guard current.pending.count + samples.count <= 96_000 else {
                onError("Superwhisper took too long to start. Release the ring and try again.")
                abort()
                return
            }
            current.pending.append(contentsOf: samples)
        }
    }

    func end() {
        guard let current = session else { return }
        current.held = false
        if current.ready { finish(current) }
    }

    func abort() {
        guard let current = session else { return }
        current.aborted = true
        current.held = false
        current.pending.removeAll()
        current.finishTask?.cancel()
        if current.ready && !current.stopping { finish(current, drain: false) }
        // If the start command is still in flight, its continuation issues Stop.
    }

    func shutDown() async {
        abort()
        let deadline = Date().addingTimeInterval(6)
        while isActive && Date() < deadline { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private func finish(_ current: Session, drain: Bool = true) {
        current.finishTask?.cancel()
        current.finishTask = Task {
            if drain {
                // Buffered opening audio may still be playing after release.
                let deadline = Date().addingTimeInterval(8)
                while queuedSeconds() > 0.005 && Date() < deadline {
                    do { try await Task.sleep(nanoseconds: 20_000_000) } catch { return }
                    guard !current.held && !current.aborted else { return }
                }
                do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
                guard !current.held && !current.aborted else { return }
            }
            guard !Task.isCancelled, !current.stopping else { return }
            current.stopping = true
            onStatus("Finishing Superwhisper…")
            do { try await stopRecording() }
            catch { onError("Could not stop Superwhisper: \(error.localizedDescription)") }
            if session === current { session = nil; onStatus(nil) }
        }
    }
}
