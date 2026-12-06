import Foundation

/// Owns a temporary default-input change. Never overwrites a later user change.
@MainActor
final class InputSwitch {
    private let read: () throws -> UInt32
    private let write: (UInt32) throws -> Void
    private var previous: UInt32?
    private var selected: UInt32?

    init(read: @escaping () throws -> UInt32, write: @escaping (UInt32) throws -> Void) {
        self.read = read
        self.write = write
    }

    func select(_ device: UInt32) throws {
        guard previous == nil else { throw InputSwitchError("A microphone switch is already active.") }
        let original = try read()
        guard original != device else { return }
        previous = original
        selected = device
        // Retain the original even if a driver reports failure after changing it.
        try write(device)
        guard try read() == device else { throw InputSwitchError("macOS did not select the ring microphone.") }
    }

    func restore() throws {
        guard let previous, let selected else { return }
        let current = try read()
        if current == selected { try write(previous) }
        self.previous = nil
        self.selected = nil
    }
}

struct InputSwitchError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
