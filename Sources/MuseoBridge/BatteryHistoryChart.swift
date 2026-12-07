import Charts
import SwiftUI

struct BatteryHistoryChart: View {
    let archive: BatteryArchive
    let ringID: UUID
    let revision: Int
    let now: Date
    @StateObject private var history = BatteryChartModel()
    @State private var selectedDate: Date?

    var body: some View {
        let data = history.graph(now: now)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Battery history").font(.callout.weight(.medium))
                Spacer()
                Picker("Each point", selection: Binding(get: { history.interval }, set: {
                    selectedDate = nil; history.chooseInterval($0)
                })) {
                    ForEach(BatteryInterval.allCases) { Text($0.label).tag($0) }
                }.fixedSize().font(.caption)
            }
            HStack {
                Button { selectedDate = nil; history.move(pages: -1) } label: { Image(systemName: "chevron.left") }
                    .help("Older history").accessibilityLabel("Older history")
                    .disabled(!history.initialized || history.position <= data.domain.lowerBound)
                Text(history.position.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                Button { selectedDate = nil; history.move(pages: 1) } label: { Image(systemName: "chevron.right") }
                    .help("Newer history").accessibilityLabel("Newer history")
                    .disabled(!history.initialized || history.position >= data.latestPosition)
                Spacer()
                Toggle("Follow latest", isOn: Binding(get: { history.followLatest }, set: { history.setFollowLatest($0) }))
                    .toggleStyle(.switch).controlSize(.mini).font(.caption)
                Button("Latest") { selectedDate = nil; history.latest() }.controlSize(.small)
            }
            if let error = history.error {
                Text("Could not load history: \(error)").font(.caption).foregroundStyle(.orange)
                Button("Retry history") { history.refresh() }
            }
            if history.initialized && history.bounds == nil {
                Text("No saved readings yet.").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(data.points) { point in
                        LineMark(x: .value("Interval", point.bucket.start), y: .value("Average battery", point.bucket.average),
                                 series: .value("Segment", point.segment))
                            .foregroundStyle(by: .value("Reported state", point.bucket.state.rawValue))
                            .interpolationMethod(.linear).accessibilityHidden(true)
                        PointMark(x: .value("Interval", point.bucket.start), y: .value("Average battery", point.bucket.average))
                            .foregroundStyle(by: .value("Reported state", point.bucket.state.rawValue)).symbolSize(24)
                            .accessibilityLabel(Text("\(history.interval.label) interval starting \(point.bucket.start.formatted(date: .abbreviated, time: .shortened))"))
                            .accessibilityValue(Text("Average \(point.bucket.average, specifier: "%.1f") percent, range \(point.bucket.minimum) to \(point.bucket.maximum), \(point.bucket.count) readings, \(point.bucket.state.rawValue)"))
                    }
                    if let selected = selected(in: data) {
                        RuleMark(x: .value("Selected interval", selected.start)).foregroundStyle(.secondary.opacity(0.5))
                    }
                }
                .chartForegroundStyleScale(["Charging": Color.green, "Not charging": Color.blue, "Mixed": Color.orange])
                .chartYScale(domain: 0...100)
                .chartXScale(domain: data.domain)
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: history.interval.visibleDuration)
                .chartScrollPosition(x: Binding(get: { history.position }, set: { history.scrolled(to: $0) }))
                .chartXSelection(value: $selectedDate)
                .chartGesture { proxy in
                    SpatialTapGesture().onEnded { value in proxy.selectXValue(at: value.location.x) }
                }
                .chartXAxis {
                    AxisMarks(values: data.ticks(visibleStart: history.position)) { _ in
                        AxisGridLine(); AxisTick(); AxisValueLabel(format: .dateTime.hour().minute())
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel { if let percent = value.as(Int.self) { Text("\(percent)%") } }
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
                .frame(height: 200)
                .background(BatteryWheelScroll { delta, width in
                    selectedDate = nil
                    history.wheel(deltaPoints: delta, plotWidth: max(1, width - 40))
                })
                .overlay(alignment: .topLeading) {
                    if history.isLoading { ProgressView("Loading history…").controlSize(.small).padding(6).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6)) }
                }
                .accessibilityLabel("Battery history. Each point is the average for \(history.interval.label). Scroll horizontally to load older saved readings.")
                if let selected = selected(in: data) {
                    Text("\(selected.start.formatted(date: .abbreviated, time: .shortened)) · \(history.interval.label) average: \(selected.average, specifier: "%.1f")% · range \(selected.minimum)–\(selected.maximum)% · \(selected.count) readings")
                        .font(.caption).monospacedDigit()
                }
                if !history.isLoading && history.buckets.isEmpty && history.bounds != nil {
                    Text("No readings in this period. Scroll to another date or choose Latest.").font(.caption).foregroundStyle(.secondary)
                }
                if history.initialized, history.bounds != nil,
                   history.position <= data.domain.lowerBound.addingTimeInterval(history.interval.seconds * 0.2) {
                    Text("Beginning of saved history.").font(.caption).foregroundStyle(.secondary)
                }
                Text("Each point averages the recorded percentages in its interval. The current interval updates live. Scroll left to load older history; scrolling pauses Follow latest. Gaps have no invented readings.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .task(id: ringID) { history.configure(store: archive, ringID: ringID) }
        .onChange(of: revision) { _, _ in history.refresh() }
    }

    private func selected(in data: BatteryGraphData) -> BatteryBucket? {
        guard let selectedDate else { return nil }
        let start = history.interval.floor(selectedDate)
        return data.points.first { $0.bucket.start == start }?.bucket
    }
}
