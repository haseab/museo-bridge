import Foundation

/// One main-queue deadline. Cancelling or replacing an attempt invalidates any
/// already queued timeout so it cannot cancel the next connection attempt.
package final class ConnectionAttemptDeadline {
    private var generation = UUID()
    private var work: DispatchWorkItem?

    package init() {}

    package func cancel() {
        generation = UUID()
        work?.cancel()
        work = nil
    }

    package func begin(after seconds: TimeInterval, onTimeout: @escaping () -> Void) {
        cancel()
        guard seconds > 0 else { return }
        let current = generation
        let pending = DispatchWorkItem { [weak self] in
            guard let self, self.generation == current else { return }
            self.work = nil
            onTimeout()
        }
        work = pending
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: pending)
    }
}
