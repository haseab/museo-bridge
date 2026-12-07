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
        let plotStart = Date(timeIntervalSince1970: 300_000)
        let input = [
            BatteryHistory.Reading(at: plotStart, percent: 10, charging: true, session: session),
            BatteryHistory.Reading(at: plotStart.addingTimeInterval(60), percent: 20, charging: true, session: session),
            BatteryHistory.Reading(at: plotStart.addingTimeInterval(120), percent: 21, charging: false, session: session),
            BatteryHistory.Reading(at: plotStart.addingTimeInterval(400), percent: 22, charging: false, session: session),
            BatteryHistory.Reading(at: plotStart.addingTimeInterval(450), percent: 23, charging: false, session: newSession)
        ]
        let plot = BatteryGraphData(readings: input, now: plotStart.addingTimeInterval(500))
        precondition(plot.points.map(\.segment) == [0, 0, 1, 2, 3], "Never draw across state, gap, or session changes")
        precondition(plot.domain.lowerBound == plotStart)
        precondition(plot.domain.upperBound.timeIntervalSince(plotStart) == BatteryGraphData.visibleDuration)
        precondition(plot.latestPosition == plotStart)
        let longPlot = BatteryGraphData(readings: [input[0], .init(at: plotStart.addingTimeInterval(7200), percent: 80, charging: true, session: session)], now: plotStart.addingTimeInterval(7200))
        precondition(longPlot.latestPosition == longPlot.domain.upperBound.addingTimeInterval(-1800))
        precondition(longPlot.domain.upperBound.timeIntervalSince1970.truncatingRemainder(dividingBy: 300) == 0)
        let expired = BatteryGraphData(readings: input, now: plotStart.addingTimeInterval(100_000))
        precondition(expired.points.isEmpty)
        print("Battery graph checks passed: five-minute bounds, 30-minute viewport, full-history scroll domain and isolated line segments.")
        print("Battery history checks passed: fresh-only data, bounds, deduplication, rising/steady/falling, stale/gap/session/charging isolation, persistence and retention.")
    }
}
