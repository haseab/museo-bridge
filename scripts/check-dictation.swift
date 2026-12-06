import Foundation

@main @MainActor
struct DictationChecks {
    enum Failure: Error { case failed }
    static func wait(_ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        precondition(condition(), "Timed out")
    }
    static func main() async {
        // Very short hold ends before cold start completes. Preserve ordered
        // opening samples and wait for output to drain before sending Stop.
        var ready = false, starts = 0, stops = 0, queue = 0.1
        var delivered: [Int16] = []
        let recorder = RingDictation(start: { starts += 1; await wait { ready } },
            stop: { stops += 1 }, output: { delivered += $0 }, queuedSeconds: { queue })
        recorder.begin(); recorder.begin()
        recorder.append([1, 2]); recorder.append([3]); recorder.end()
        await wait { starts == 1 }
        precondition(delivered.isEmpty && stops == 0)
        ready = true
        await wait { delivered == [1, 2, 3] }
        precondition(stops == 0)
        queue = 0
        let drainFinished = Date()
        await wait { !recorder.isActive }
        precondition(Date().timeIntervalSince(drainFinished) < 0.8, "Unexpected stop timeout after drain")
        precondition(starts == 1 && stops == 1)

        // Press again during the drain delay: continue the same session, and
        // stop once after the final release rather than stopping the new hold.
        ready = true; delivered = []; starts = 0; stops = 0
        recorder.begin(); await wait { starts == 1 }
        try? await Task.sleep(nanoseconds: 10_000_000)
        recorder.end(); recorder.begin(); recorder.append([4, 5])
        try? await Task.sleep(nanoseconds: 180_000_000)
        precondition(starts == 1 && stops == 0 && delivered == [4, 5])
        recorder.end(); await wait { !recorder.isActive }
        precondition(stops == 1)

        // Stop routing while launch is pending: never replay buffered speech,
        // and stop the eventual Superwhisper recording exactly once.
        ready = false; delivered = []; starts = 0; stops = 0
        recorder.begin(); recorder.append([6]); recorder.abort()
        await wait { starts == 1 }; ready = true
        await wait { !recorder.isActive }
        precondition(delivered.isEmpty && stops == 1)

        // Failed launches do not leak buffered speech or issue unrelated Stop.
        var errors = 0
        let failed = RingDictation(start: { throw Failure.failed }, stop: { stops += 1 },
            output: { _ in preconditionFailure("No output after failed start") }, queuedSeconds: { 0 })
        failed.onError = { _ in errors += 1 }
        failed.begin(); await wait { !failed.isActive }
        precondition(errors == 1 && stops == 1)

        // A hung launch cannot consume unbounded memory; cleanup after it resumes.
        ready = false; starts = 0; stops = 0; delivered = []
        recorder.begin(); recorder.append([Int16](repeating: 1, count: 96_001))
        await wait { starts == 1 }; ready = true
        await wait { !recorder.isActive }
        precondition(delivered.isEmpty && stops == 1)
        // The system input changes before Start, stays selected through the
        // drain, and is restored even if Stop fails.
        var input: UInt32 = 10
        var events: [String] = []
        let mic = InputSwitch(read: { input }, write: { input = $0 })
        queue = 0.1
        let switched = RingDictation(start: {
            try mic.select(20)
            precondition(input == 20)
            events.append("start")
        }, stop: {
            precondition(input == 20)
            events.append("stop")
            try mic.restore()
            throw Failure.failed
        }, output: { _ in }, queuedSeconds: { queue })
        switched.begin()
        await wait { events == ["start"] }
        switched.end()
        try? await Task.sleep(nanoseconds: 30_000_000)
        precondition(input == 20 && events == ["start"])
        queue = 0
        await wait { !switched.isActive }
        precondition(input == 10 && events == ["start", "stop"])
        print("Dictation checks passed: short holds, buffering/drain, repeated presses, abort, failed start, bounded startup.")
    }
}
