import Foundation

@main struct BatteryChecks {
    static func main() throws {
        let ring = UUID(), session = UUID(), start = Date(timeIntervalSince1970: 1_000_000)
        var history = BatteryHistory()
        precondition(!history.record(ringID: ring, percent: 18, charging: true, at: start, session: session, isCached: true))
        precondition(!history.record(ringID: ring, percent: 101, charging: true, at: start, session: session))
        precondition(history.record(ringID: ring, percent: 18, charging: true, at: start, session: session))
        precondition(!history.record(ringID: ring, percent: 25, charging: true, at: start, session: session))
        precondition(history.trend(now: start, ringID: ring, session: session).contains("Collecting"))
        history.record(ringID: ring, percent: 20, charging: true, at: start.addingTimeInterval(60), session: session)
        precondition(history.trend(now: start.addingTimeInterval(60), ringID: ring, session: session).contains("18% → 20%"))
        precondition(history.recentSegment(now: start.addingTimeInterval(241), ringID: ring, session: session).isEmpty)
        precondition(history.recentSegment(now: start.addingTimeInterval(60), ringID: UUID(), session: session).isEmpty)
        precondition(history.recentSegment(now: start.addingTimeInterval(60), ringID: ring, session: UUID()).isEmpty)
        let decoded = try JSONDecoder().decode(BatteryHistory.self, from: JSONEncoder().encode(history))
        precondition(decoded.readings == history.readings && decoded.ringID == ring)
        history.record(ringID: ring, percent: 20, charging: false, at: start.addingTimeInterval(120), session: session)
        precondition(history.recentSegment(now: start.addingTimeInterval(120), ringID: ring, session: session).count == 1)
        history.record(ringID: ring, percent: 20, charging: false, at: start.addingTimeInterval(180), session: session)
        precondition(history.trend(now: start.addingTimeInterval(180), ringID: ring, session: session).contains("No increase"))
        history.record(ringID: ring, percent: 19, charging: false, at: start.addingTimeInterval(240), session: session)
        precondition(history.trend(now: start.addingTimeInterval(240), ringID: ring, session: session).contains("decreased"))
        history.record(ringID: ring, percent: 18, charging: false, at: start.addingTimeInterval(500), session: session)
        precondition(history.recentSegment(now: start.addingTimeInterval(500), ringID: ring, session: session).count == 1)
        let newSession = UUID()
        history.record(ringID: ring, percent: 30, charging: true, at: start.addingTimeInterval(560), session: newSession)
        precondition(history.recentSegment(now: start.addingTimeInterval(560), ringID: ring, session: newSession).count == 1)
        let otherRing = UUID()
        history.record(ringID: otherRing, percent: 40, charging: true, at: start.addingTimeInterval(620), session: session)
        precondition(history.readings.count == 1 && history.ringID == otherRing)
        for i in 1...1500 {
            history.record(ringID: otherRing, percent: i % 100, charging: true, at: start.addingTimeInterval(620 + Double(i)), session: session)
        }
        precondition(history.readings.count == BatteryHistory.maximumCount)
        history.record(ringID: otherRing, percent: 50, charging: true, at: start.addingTimeInterval(100_000), session: session)
        precondition(history.readings.count == 1)
        print("Battery history checks passed: fresh-only data, bounds, deduplication, rising/steady/falling, stale/gap/session/charging isolation, persistence and retention.")
    }
}
