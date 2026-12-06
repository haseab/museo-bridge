import Foundation

@main @MainActor
struct InputSwitchChecks {
    enum Failure: Error { case unavailable }
    static func main() throws {
        var device: UInt32 = 1
        var writes: [UInt32] = []
        var failWrite = false
        let mic = InputSwitch(read: { device }, write: {
            if failWrite { throw Failure.unavailable }
            writes.append($0); device = $0
        })
        try mic.select(2)
        precondition(device == 2 && writes == [2])
        try mic.restore()
        precondition(device == 1 && writes == [2, 1])
        try mic.restore()
        precondition(writes.count == 2)
        try mic.select(2)
        device = 3 // A later user selection must survive release.
        try mic.restore()
        precondition(device == 3 && writes.count == 3)
        try mic.select(3) // Already selected: no restoration to another device.
        try mic.restore()
        precondition(device == 3 && writes.count == 3)
        failWrite = true
        do { try mic.select(2); preconditionFailure("Expected switch failure") } catch {}
        failWrite = false
        try mic.restore()
        precondition(device == 3)
        try mic.select(2)
        failWrite = true
        do { try mic.restore(); preconditionFailure("Expected restore failure") } catch {}
        failWrite = false
        try mic.restore() // Failed restore remains retryable.
        precondition(device == 3)
        print("Input switch checks passed: restore, manual override, already selected, failed switch, retryable restore.")
    }
}
