import Foundation

@main
struct ConnectionChecks {
    static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
    @MainActor static func main() async throws {
        let deadline = ConnectionAttemptDeadline()
        var expired: [String] = []
        deadline.begin(after: 0.03) { expired.append("cancelled") }
        deadline.cancel()
        await pause(0.07)
        precondition(expired.isEmpty, "Cancelled attempt must not time out")
        deadline.begin(after: 0.03) { expired.append("old") }
        deadline.begin(after: 0.08) { expired.append("new") }
        await pause(0.05)
        precondition(!expired.contains("old"), "Old timeout must not cancel a new attempt")
        await pause(0.15)
        precondition(expired == ["new"])
        deadline.begin(after: 0.03) { expired.append("ready") }
        deadline.cancel() // Same path as protocol-ready completion.
        await pause(0.06)
        precondition(expired == ["new"])

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = ConnectionDiagnostics(directory: dir)
        for i in 0..<120 { log.append("event-\(i)") }
        let recent = log.recent
        precondition(recent.count == 100 && recent.first!.contains("event-20"))
        let url = log.url
        let text = try String(contentsOf: url, encoding: .utf8)
        precondition(text.contains("event-0") && text.contains("event-119"))
        try Data(repeating: 65, count: 1_000_100).write(to: url)
        log.append("after-rotation")
        precondition(FileManager.default.fileExists(atPath: dir.appendingPathComponent("connection.previous.log").path))
        let rotated = try String(contentsOf: url, encoding: .utf8)
        precondition(rotated.contains("after-rotation"))
        print("Connection checks passed: cancel, replaced attempt, timeout, ready cleanup, persistent logs, bounded recent events and rotation.")
    }
}
