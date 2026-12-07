import Foundation

struct BatteryGraphData {
    struct Point: Identifiable {
        let reading: BatteryHistory.Reading
        let segment: Int
        var id: Date { reading.at }
    }
    static let tick: TimeInterval = 5 * 60
    static let visibleDuration: TimeInterval = 30 * 60
    let points: [Point]
    let domain: ClosedRange<Date>
    var latestPosition: Date { max(domain.lowerBound, domain.upperBound.addingTimeInterval(-Self.visibleDuration)) }

    init(readings: [BatteryHistory.Reading], now: Date) {
        let valid = readings.filter {
            (0...100).contains($0.percent) && $0.at <= now && now.timeIntervalSince($0.at) <= BatteryHistory.retention
        }
        var segment = 0
        var previous: BatteryHistory.Reading?
        points = valid.map { reading in
            if let previous, reading.session != previous.session || reading.charging != previous.charging ||
                reading.at.timeIntervalSince(previous.at) > 180 { segment += 1 }
            previous = reading
            return Point(reading: reading, segment: segment)
        }
        let first = valid.first?.at ?? now
        let last = valid.last?.at ?? first
        let start = Date(timeIntervalSince1970: floor(first.timeIntervalSince1970 / Self.tick) * Self.tick)
        let end = Date(timeIntervalSince1970: (floor(last.timeIntervalSince1970 / Self.tick) + 1) * Self.tick)
        domain = start...max(end, start.addingTimeInterval(Self.visibleDuration))
    }
}
