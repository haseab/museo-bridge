import Foundation

/// Bounded live-status cache; BatteryArchive retains durable history. Cached UI values never enter either.
struct BatteryHistory: Codable {
    struct Reading: Codable, Equatable {
        let at: Date
        let percent: Int
        let charging: Bool
        let session: UUID
    }
    private(set) var ringID: UUID?
    private(set) var readings: [Reading] = []
    static let maximumCount = 1_440
    static let retention: TimeInterval = 24 * 60 * 60

    @discardableResult
    mutating func record(ringID: UUID, percent: Int, charging: Bool, at: Date, session: UUID, isCached: Bool = false) -> Bool {
        guard !isCached, (0...100).contains(percent) else { return false }
        if self.ringID != ringID { self.ringID = ringID; readings = [] }
        guard readings.last.map({ at > $0.at }) ?? true else { return false }
        readings.removeAll { at.timeIntervalSince($0.at) > Self.retention }
        readings.append(Reading(at: at, percent: percent, charging: charging, session: session))
        if readings.count > Self.maximumCount { readings.removeFirst(readings.count - Self.maximumCount) }
        return true
    }

    /// Do not infer a trend across reconnects, charging changes, or missed polling periods.
    func recentSegment(now: Date, ringID: UUID?, session: UUID) -> [Reading] {
        guard self.ringID == ringID, let last = readings.last,
              last.session == session, now.timeIntervalSince(last.at) >= 0,
              now.timeIntervalSince(last.at) <= 180 else { return [] }
        var segment: [Reading] = [last]
        for reading in readings.dropLast().reversed() {
            guard reading.session == session, reading.charging == last.charging,
                  segment.last!.at.timeIntervalSince(reading.at) <= 180,
                  last.at.timeIntervalSince(reading.at) <= 30 * 60 else { break }
            segment.append(reading)
        }
        return segment.reversed()
    }

    func trend(now: Date, ringID: UUID?, session: UUID) -> String {
        let segment = recentSegment(now: now, ringID: ringID, session: session)
        guard let first = segment.first, let last = segment.last,
              last.at.timeIntervalSince(first.at) >= 60 else {
            return "Collecting fresh readings to check whether charge is increasing…"
        }
        let minutes = max(1, Int(last.at.timeIntervalSince(first.at) / 60))
        let change = last.percent - first.percent
        if change == 0 { return "No increase observed over \(minutes) min (\(last.percent)%)." }
        let direction = change > 0 ? "increased" : "decreased"
        return "Reported charge \(direction): \(first.percent)% → \(last.percent)% over \(minutes) min."
    }
}
