import Foundation

// Transport stand-in; exercises the production button-map parsing and write/read-back state machine.
final class RingBLEManager {
    var isProtocolReady = true
    var firmwareVersion: String? = "1.73"
    var buttonMap: RingButtonMap?
    var pendingButtonMapWrite: PendingButtonMapWrite?
    var isButtonMapWriteQueued = false
    var commands: [(TreatyCommand, Data)] = []
    func send(_ command: TreatyCommand, payload: Data = Data()) { commands.append((command, payload)) }
}
@main struct ButtonMapChecks {
    static func main() {
        let manager = RingBLEManager()
        manager.firmwareVersion = "1.67"
        precondition(!manager.supportsButtonMap)
        var results: [RingButtonMapWrite] = []
        manager.setButtonMap(.classic) { results.append($0) }
        precondition(results == [.refused("this firmware has no button map")])
        results = []
        manager.firmwareVersion = "1.73"
        var map = RingButtonMap.classic
        map[.click] = .stream
        map.slots[5] = 0x91 // Reserved data must survive editing.
        precondition(RingButtonMap(payload: map.payload) == map)
        manager.setButtonMap(map) { results.append($0) }
        precondition(manager.commands.last!.0 == .setButtonMap)
        precondition(manager.commands.last!.1 == map.payload)
        precondition(manager.handleButtonMapReply(0))
        precondition(results.isEmpty, "An ACK alone must not claim settings were saved")
        precondition(manager.commands.last!.0 == .getButtonMap)
        manager.handleButtonMap(map.payload)
        precondition(results == [.saved(map)])
        precondition(manager.buttonMap == map)
        manager.setButtonMap(map) { results.append($0) }
        manager.handleButtonMap(RingButtonMap.classic.payload)
        precondition(results.last == .mismatch(.classic))
        manager.setButtonMap(map) { results.append($0) }
        _ = manager.handleButtonMapReply(0x16)
        precondition(results.last == .rejected(0x16))
        var bad = map; bad.streamMinutes = 0
        manager.setButtonMap(bad) { results.append($0) }
        precondition(results.last == .refused("stream minutes must be 1 to 30"))
        manager.setButtonMap(map) { results.append($0) }
        RunLoop.current.run(until: Date().addingTimeInterval(4.2))
        precondition(results.last == .timedOut)
        precondition(manager.pendingButtonMapWrite == nil)
        print("Button map checks passed: firmware gate, wire preservation, ACK/read-back, saved, mismatch, rejection, validation and timeout.")
    }
}
