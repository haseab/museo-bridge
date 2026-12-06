import AppKit

/// Explicit, idempotent URL actions also used by Superwhisper's official CLI.
/// LaunchServices delivers the URL without stealing focus from the text field.
@MainActor
enum SuperwhisperControl {
    static let bundleID = "com.superduper.superwhisper"

    static func start() async throws {
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        try await send("start")
        // URL delivery acknowledges launch, not microphone readiness. Keep the
        // opening audio buffered during this warm-up (no readiness API exists).
        try await Task.sleep(nanoseconds: wasRunning ? 650_000_000 : 1_800_000_000)
    }

    static func stop() async throws {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { return }
        try await send("stop")
    }

    private static func send(_ action: String) async throws {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw BridgeError("Install Superwhisper before using ring dictation.")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let url = URL(string: "superwhisper://record/\(action)")!
        let _: NSRunningApplication = try await withCheckedThrowingContinuation { continuation in
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { app, error in
                if let error { continuation.resume(throwing: error) }
                else if let app { continuation.resume(returning: app) }
                else { continuation.resume(throwing: BridgeError("Superwhisper did not accept the recording command.")) }
            }
        }
    }
}
