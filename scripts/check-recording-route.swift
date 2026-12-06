import Foundation

@main @MainActor
struct RecordingRouteChecks {
    enum Failure: Error { case failed }
    static func main() async throws {
        var events: [String] = []
        var outputActive = true, selected = false
        var failCapture = false, failOutput = false, failStop = false
        let route = RecordingRoute(selectInput: {
            precondition(!outputActive, "Output must be absent when default input changes")
            selected = true; events.append("select")
        }, restoreInput: {
            precondition(!outputActive, "Output must be absent when restoring input")
            selected = false; events.append("restore")
        }, startCapture: {
            precondition(selected && !outputActive)
            events.append("capture-start")
            // Simulates asynchronous default-route notifications during warmup.
            await Task.yield()
            precondition(!outputActive, "A route-change notification must find no old engine")
            if failCapture { throw Failure.failed }
        }, stopCapture: {
            precondition(selected)
            events.append("capture-stop")
            if failStop { throw Failure.failed }
        }, startOutput: {
            precondition(selected)
            events.append("output-start")
            if failOutput { throw Failure.failed }
            outputActive = true
        }, stopOutput: {
            outputActive = false; events.append("output-stop")
        })
        for _ in 0..<3 {
            events = []
            try await route.begin()
            precondition(outputActive && selected)
            try await route.finish()
            precondition(!outputActive && !selected)
            precondition(events == ["output-stop", "restore", "select", "capture-start", "output-start", "capture-stop", "output-stop", "restore"])
        }
        failCapture = true; events = []
        do { try await route.begin(); preconditionFailure("Expected failed capture") } catch {}
        precondition(!outputActive && !selected && !events.contains("capture-stop") && !events.contains("output-start"))
        failCapture = false; failOutput = true; events = []
        do { try await route.begin(); preconditionFailure("Expected failed output") } catch {}
        precondition(!outputActive && !selected && events.suffix(3) == ["capture-stop", "output-stop", "restore"])
        failOutput = false; failStop = true
        try await route.begin()
        do { try await route.finish(); preconditionFailure("Expected failed stop") } catch {}
        precondition(!outputActive && !selected)
        print("Recording route checks passed: switch before engine creation, stop before restore, repeated holds, capture/output/stop failures.")
    }
}
