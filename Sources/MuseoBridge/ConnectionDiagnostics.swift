import Foundation

@MainActor
final class ConnectionDiagnostics {
    let url: URL
    private(set) var recent: [String] = []
    private let formatter = ISO8601DateFormatter()

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Museo Bridge", isDirectory: true)) {
        url = directory.appendingPathComponent("connection.log")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    @discardableResult func append(_ message: String) -> String {
        let line = "\(formatter.string(from: Date())) \(message)"
        recent.append(line)
        if recent.count > 100 { recent.removeFirst(recent.count - 100) }
        do {
            if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? NSNumber, size.intValue > 1_000_000 {
                let previous = url.deletingLastPathComponent().appendingPathComponent("connection.previous.log")
                try? FileManager.default.removeItem(at: previous)
                try FileManager.default.moveItem(at: url, to: previous)
            }
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            let file = try FileHandle(forWritingTo: url)
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: Data((line + "\n").utf8))
        } catch {
            NSLog("Museo Bridge: could not write connection log: %@", error.localizedDescription)
        }
        return line
    }
}
