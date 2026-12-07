import Combine
import Foundation

@MainActor
final class BatteryChartModel: ObservableObject {
    @Published private(set) var interval: BatteryInterval
    @Published private(set) var buckets: [BatteryBucket] = []
    @Published private(set) var bounds: ClosedRange<Date>?
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published private(set) var position = Date()
    @Published private(set) var followLatest = true
    @Published private(set) var initialized = false
    private var store: BatteryArchive?
    private var ringID: UUID?
    private var loadedRange: Range<Date>?
    private var task: Task<Void, Never>?
    private var scrollTask: Task<Void, Never>?
    private var requestID = UUID()
    private var queryInFlight = false
    private var programmaticUntil = Date.distantPast
    private let defaults: UserDefaults
    private let clock: () -> Date

    init(defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init) {
        self.defaults = defaults; self.clock = clock
        self.interval = BatteryInterval(rawValue: defaults.integer(forKey: "batteryChartInterval")) ?? .fiveMinutes
    }

    func graph(now: Date) -> BatteryGraphData {
        BatteryGraphData(buckets: buckets, bounds: bounds, interval: interval, now: now)
    }
    func configure(store: BatteryArchive, ringID: UUID) {
        guard self.ringID != ringID || self.store == nil else { return }
        self.store = store; self.ringID = ringID
        initialized = false; loadedRange = nil; buckets = []; bounds = nil; followLatest = true
        reload()
    }
    func chooseInterval(_ interval: BatteryInterval) {
        guard self.interval != interval else { return }
        self.interval = interval
        defaults.set(interval.rawValue, forKey: "batteryChartInterval")
        loadedRange = nil; buckets = []
        programmaticUntil = clock().addingTimeInterval(0.3)
        if initialized { position = clamped(position) }
        reload()
    }
    func setFollowLatest(_ value: Bool) {
        followLatest = value
        if value { latest() }
    }
    func latest() {
        followLatest = true
        programmaticUntil = clock().addingTimeInterval(0.3)
        position = graph(now: clock()).latestPosition
        reload()
    }
    private func clamped(_ value: Date) -> Date {
        let data = graph(now: clock())
        return min(max(value, data.domain.lowerBound), data.latestPosition)
    }
    func scrolled(to value: Date) {
        guard initialized else { return }
        guard clock() > programmaticUntil else { return }
        let next = clamped(value)
        guard abs(next.timeIntervalSince(position)) > 0.01 else { return }
        position = next
        if abs(position.timeIntervalSince(graph(now: clock()).latestPosition)) > 1 {
            followLatest = false
        }
        let duration = interval.visibleDuration
        if let loadedRange,
           position >= loadedRange.lowerBound.addingTimeInterval(duration * 0.25),
           position.addingTimeInterval(duration * 1.25) <= loadedRange.upperBound {
            scrollTask?.cancel(); scrollTask = nil
            if !queryInFlight { isLoading = false }
            return
        }
        requestScrollPage()
    }
    func wheel(deltaPoints: Double, plotWidth: Double) {
        guard deltaPoints.isFinite, plotWidth.isFinite, plotWidth > 0 else { return }
        scrolled(to: position.addingTimeInterval(-deltaPoints * interval.visibleDuration / plotWidth))
    }
    func move(pages: Int) {
        guard initialized else { return }
        followLatest = false
        programmaticUntil = clock().addingTimeInterval(0.3)
        position = clamped(position.addingTimeInterval(Double(pages) * interval.visibleDuration))
        reload()
    }
    func refresh() { reload() }
    private func requestScrollPage() {
        guard scrollTask == nil else { return }
        isLoading = true
        // Throttle rather than debounce: sustained trackpad scrolling must still fetch pages.
        scrollTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 100_000_000)
                guard let self else { return }
                self.scrollTask = nil
                self.reload()
            } catch is CancellationError {} catch {}
        }
    }
    private func reload() {
        guard let store, let ringID else { return }
        scrollTask?.cancel(); scrollTask = nil
        task?.cancel()
        let id = UUID(); requestID = id
        let interval = self.interval
        let start = followLatest || !initialized ? nil : position
        isLoading = true; queryInFlight = true; error = nil
        task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let page = try await store.page(for: ringID, interval: interval, visibleStart: start, now: self?.clock() ?? Date())
                try Task.checkCancellation()
                guard let self, self.requestID == id else { return }
                if !self.followLatest, let bounds = page.bounds {
                    let expectedStart = max(self.position, interval.floor(bounds.lowerBound))
                    let expectedEnd = min(self.position.addingTimeInterval(interval.visibleDuration), interval.floor(bounds.upperBound).addingTimeInterval(interval.seconds))
                    guard page.loadedRange.lowerBound <= expectedStart && page.loadedRange.upperBound >= expectedEnd else {
                        self.isLoading = false; self.queryInFlight = false
                        self.requestScrollPage()
                        return
                    }
                }
                self.bounds = page.bounds; self.buckets = page.buckets; self.loadedRange = page.loadedRange
                if self.followLatest || !self.initialized {
                    self.programmaticUntil = clock().addingTimeInterval(0.3)
                    self.position = self.graph(now: clock()).latestPosition
                }
                self.initialized = true; self.isLoading = false; self.queryInFlight = false
            } catch is CancellationError {
                // A newer scroll, interval change or ring has superseded this result.
            } catch {
                guard let self, self.requestID == id else { return }
                self.isLoading = false; self.queryInFlight = false; self.error = error.localizedDescription
            }
        }
    }
}
