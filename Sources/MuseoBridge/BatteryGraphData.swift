import Foundation

enum BatteryInterval: Int, CaseIterable, Identifiable, Sendable {
    case minute = 60, fiveMinutes = 300, fifteenMinutes = 900, halfHour = 1800, hour = 3600
    var id: Int { rawValue }
    var seconds: TimeInterval { Double(rawValue) }
    var visibleDuration: TimeInterval { seconds * 6 }
    var label: String {
        switch self {
        case .minute: return "1 min"
        case .fiveMinutes: return "5 min"
        case .fifteenMinutes: return "15 min"
        case .halfHour: return "30 min"
        case .hour: return "1 hour"
        }
    }
    func floor(_ date: Date) -> Date {
        Date(timeIntervalSince1970: Foundation.floor(date.timeIntervalSince1970 / seconds) * seconds)
    }
}

struct BatteryBucket: Identifiable, Equatable, Sendable {
    enum ChargeState: String, Sendable { case charging = "Charging", notCharging = "Not charging", mixed = "Mixed" }
    let start: Date
    let average: Double
    let minimum: Int
    let maximum: Int
    let count: Int
    let firstAt: Date
    let lastAt: Date
    let state: ChargeState
    let hasBreak: Bool
    let session: String
    var id: Date { start }
}

struct BatteryArchivePage: Sendable {
    let bounds: ClosedRange<Date>?
    let loadedRange: Range<Date>
    let buckets: [BatteryBucket]
}

struct BatteryGraphData {
    struct Point: Identifiable {
        let bucket: BatteryBucket
        let segment: Int
        var id: Date { bucket.start }
    }
    let interval: BatteryInterval
    let points: [Point]
    let domain: ClosedRange<Date>
    var latestPosition: Date { max(domain.lowerBound, domain.upperBound.addingTimeInterval(-interval.visibleDuration)) }

    init(buckets: [BatteryBucket], bounds: ClosedRange<Date>?, interval: BatteryInterval, now: Date) {
        self.interval = interval
        var segment = 0
        var previous: BatteryBucket?
        points = buckets.map { bucket in
            if let previous,
               bucket.start.timeIntervalSince(previous.start) > interval.seconds * 1.01 ||
               bucket.hasBreak || previous.hasBreak || bucket.session != previous.session || bucket.state != previous.state {
                segment += 1
            }
            previous = bucket
            return Point(bucket: bucket, segment: segment)
        }
        let end = interval.floor(bounds?.upperBound ?? now).addingTimeInterval(interval.seconds)
        let first = min(interval.floor(bounds?.lowerBound ?? now), end.addingTimeInterval(-interval.visibleDuration))
        domain = first...end
    }

    func ticks(visibleStart: Date) -> [Date] {
        // Generate only viewport ticks, even if the archive spans years.
        let first = interval.floor(visibleStart)
        return (0...7).map { first.addingTimeInterval(Double($0) * interval.seconds) }
    }
}
