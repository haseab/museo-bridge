import Foundation

@main struct BatteryArchiveChecks {
    @MainActor static func settled(_ model: BatteryChartModel) async throws {
        let end = Date().addingTimeInterval(5)
        while model.isLoading && Date() < end { try await Task.sleep(nanoseconds: 5_000_000) }
        precondition(!model.isLoading && model.error == nil, "Chart page did not finish: \(model.error ?? "timeout")")
    }
    @MainActor static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("history.sqlite3")
        let ring = UUID(), otherRing = UUID(), session = UUID()
        let start = Date(timeIntervalSince1970: 3_600_000)
        let store = BatteryArchive(url: path)
        var legacy = BatteryHistory()
        for i in 0..<10 { legacy.record(ringID: ring, percent: 10 + i, charging: true, at: start.addingTimeInterval(Double(i * 60)), session: session) }
        try await store.migrate(legacy)
        try await store.migrate(legacy)
        var page = try await store.page(for: ring, interval: .fiveMinutes, visibleStart: start, now: start.addingTimeInterval(600))
        precondition(page.buckets.reduce(0) { $0 + $1.count } == 10, "Migration must be idempotent")
        precondition(page.buckets[0].average == 12 && page.buckets[0].minimum == 10 && page.buckets[0].maximum == 14)
        precondition(page.buckets[0].count == 5)
        let hourly = try await store.page(for: ring, interval: .hour, visibleStart: start, now: start.addingTimeInterval(600))
        precondition(hourly.buckets.count == 1 && hourly.buckets[0].average == 14.5 && hourly.buckets[0].count == 10)
        try await store.append(ringID: ring, reading: .init(at: start, percent: 99, charging: false, session: session))
        page = try await store.page(for: ring, interval: .fiveMinutes, visibleStart: start, now: start.addingTimeInterval(600))
        precondition(page.buckets[0].average == 12, "Duplicate timestamps must not rewrite a measurement")
        try await store.append(ringID: otherRing, reading: .init(at: start, percent: 99, charging: true, session: session))
        let other = try await store.page(for: otherRing, interval: .hour, visibleStart: start, now: start)
        precondition(other.buckets.count == 1 && other.buckets[0].average == 99, "Rings must not mix")
        // More than the former 24-hour/1,440-reading limit, plus a long gap to a later month.
        for i in 10..<1600 {
            try await store.append(ringID: ring, reading: .init(at: start.addingTimeInterval(Double(i * 60)), percent: i % 100, charging: true, session: session))
        }
        let late = start.addingTimeInterval(40 * 86400)
        try await store.append(ringID: ring, reading: .init(at: late, percent: 55, charging: false, session: UUID()))
        let reopened = BatteryArchive(url: path)
        let newest = try await reopened.page(for: ring, interval: .hour, visibleStart: nil, now: late)
        precondition(newest.bounds?.lowerBound == start && newest.bounds?.upperBound == late, "Old readings survive indefinitely and after reopening")
        let old = try await reopened.page(for: ring, interval: .hour, visibleStart: start, now: late)
        precondition(old.buckets.reduce(0) { $0 + $1.count } > 0, "Scrolling back must fetch old data")
        precondition(old.buckets.count <= 20 && newest.buckets.count <= 20, "Pages remain bounded")
        let empty = try await reopened.page(for: ring, interval: .hour, visibleStart: start.addingTimeInterval(20 * 86400), now: late)
        precondition(empty.buckets.isEmpty && empty.bounds != nil, "An empty period is distinct from an empty archive")
        let missing = try await reopened.page(for: UUID(), interval: .hour, visibleStart: nil, now: late)
        precondition(missing.bounds == nil)
        let recent = try await reopened.recent(for: ring, now: late)
        precondition(recent.count == 1 && recent[0].percent == 55, "Recent-memory cache stays separate from the complete archive")
        // Charging transitions inside a bucket must be labeled mixed; session/gap breaks must survive aggregation.
        let mixedRing = UUID()
        try await store.append(ringID: mixedRing, reading: .init(at: start, percent: 20, charging: true, session: session))
        try await store.append(ringID: mixedRing, reading: .init(at: start.addingTimeInterval(60), percent: 40, charging: false, session: session))
        try await store.append(ringID: mixedRing, reading: .init(at: start.addingTimeInterval(3600), percent: 80, charging: true, session: UUID()))
        let mixed = try await store.page(for: mixedRing, interval: .hour, visibleStart: start, now: late)
        precondition(mixed.buckets[0].state == .mixed && mixed.buckets[0].average == 30)
        precondition(mixed.buckets[1].hasBreak)
        let graph = BatteryGraphData(buckets: mixed.buckets, bounds: mixed.bounds, interval: .hour, now: late)
        precondition(graph.points.map(\.segment) == [0, 1])
        precondition(graph.interval.visibleDuration == 21600 && graph.ticks(visibleStart: start).count == 8)
        precondition(graph.domain.upperBound == start.addingTimeInterval(7200), "Short archives must not pad the timeline into future hours")
        // Invalid migration rolls back both data and its completion marker, allowing a later retry.
        let badRing = UUID()
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
        object["ringID"] = badRing.uuidString
        var rows = object["readings"] as! [[String: Any]]
        rows[1]["percent"] = 101; object["readings"] = rows
        let bad = try JSONDecoder().decode(BatteryHistory.self, from: JSONSerialization.data(withJSONObject: object))
        do { try await store.migrate(bad); preconditionFailure("Invalid migration should fail") } catch {}
        let rolledBack = try await store.page(for: badRing, interval: .hour, visibleStart: nil, now: late)
        precondition(rolledBack.bounds == nil)
        rows[1]["percent"] = 11; object["readings"] = rows
        let repaired = try JSONDecoder().decode(BatteryHistory.self, from: JSONSerialization.data(withJSONObject: object))
        try await store.migrate(repaired)
        let repairedPage = try await store.page(for: badRing, interval: .hour, visibleStart: start, now: late)
        precondition(repairedPage.buckets.reduce(0) { $0 + $1.count } == 10)
        // Exercise paging controller: old results/intervals cannot replace the most recent choice.
        let suite = "museo-chart-check-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var clock = late
        let model = BatteryChartModel(defaults: defaults, clock: { clock })
        model.configure(store: reopened, ringID: ring)
        try await settled(model)
        model.chooseInterval(.hour)
        try await settled(model)
        clock = clock.addingTimeInterval(1)
        model.scrolled(to: start)
        try await settled(model)
        precondition(!model.followLatest && model.position == start && model.buckets.first?.start == start)
        model.refresh() // New measurements should not jump the user out of old history.
        try await settled(model)
        precondition(model.position == start && !model.followLatest)
        model.chooseInterval(.minute)
        model.chooseInterval(.fifteenMinutes)
        try await settled(model)
        precondition(model.interval == .fifteenMinutes && model.buckets.count <= 20)
        model.latest()
        try await settled(model)
        precondition(model.followLatest && model.position > start)
        let latestPosition = model.position
        clock = clock.addingTimeInterval(1)
        model.wheel(deltaPoints: 100, plotWidth: 600)
        try await settled(model)
        precondition(!model.followLatest && model.position == latestPosition.addingTimeInterval(-900), "Horizontal wheel delta must move the time viewport")
        model.wheel(deltaPoints: -100, plotWidth: 600)
        try await settled(model)
        precondition(model.position == latestPosition, "Negative wheel delta must navigate toward newer readings")
        model.wheel(deltaPoints: 100, plotWidth: 600)
        try await settled(model)
        let wheeled = model.position
        model.move(pages: -1)
        try await settled(model)
        precondition(model.position == wheeled.addingTimeInterval(-model.interval.visibleDuration))
        model.move(pages: 1)
        try await settled(model)
        precondition(model.position == wheeled)
        model.latest()
        try await settled(model)
        precondition(model.position == latestPosition)
        model.chooseInterval(.minute)
        try await settled(model)
        clock = clock.addingTimeInterval(1)
        let middle = start.addingTimeInterval(12 * 3600)
        model.scrolled(to: middle)
        try await settled(model)
        let initialBucket = model.buckets.first?.start
        clock = clock.addingTimeInterval(1)
        model.scrolled(to: middle.addingTimeInterval(-1200))
        model.scrolled(to: middle)
        precondition(!model.isLoading, "Returning to a cached page must cancel a pending prefetch spinner")
        var loadedDuringGesture = false
        for i in 1...60 {
            clock = clock.addingTimeInterval(0.02)
            model.scrolled(to: middle.addingTimeInterval(Double(-i * 20)))
            try await Task.sleep(nanoseconds: 10_000_000)
            if model.buckets.first?.start != initialBucket { loadedDuringGesture = true }
        }
        precondition(loadedDuringGesture, "Continuous scrolling must load pages before the gesture stops")
        try await settled(model)
        print("Battery archive checks passed: durable history beyond 24h/1,440 samples, restart, migration/rollback, duplicates, ring isolation, averages, gaps, bounded paging, empty periods, interval changes and follow/scroll behavior.")
    }
}
