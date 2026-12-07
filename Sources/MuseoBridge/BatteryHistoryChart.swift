import Charts
import SwiftUI

struct BatteryHistoryChart: View {
    let readings: [BatteryHistory.Reading]
    let now: Date
    @State private var scrollPosition = Date()
    @State private var followLatest = true
    @State private var selectedDate: Date?

    private var graph: BatteryGraphData { BatteryGraphData(readings: readings, now: now) }

    var body: some View {
        let data = graph
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Battery history").font(.callout.weight(.medium))
                Spacer()
                Toggle("Follow latest", isOn: $followLatest).toggleStyle(.switch).controlSize(.mini).font(.caption)
                Button("Latest") { followLatest = true; scrollPosition = data.latestPosition }
                    .controlSize(.small)
            }
            if data.points.isEmpty {
                Text("No readings in the last 24 hours.").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(data.points) { point in
                        LineMark(x: .value("Time", point.reading.at), y: .value("Battery", point.reading.percent),
                                 series: .value("Segment", point.segment))
                            .foregroundStyle(by: .value("Reported state", point.reading.charging ? "Charging" : "Not charging"))
                            .interpolationMethod(.linear)
                        PointMark(x: .value("Time", point.reading.at), y: .value("Battery", point.reading.percent))
                            .foregroundStyle(by: .value("Reported state", point.reading.charging ? "Charging" : "Not charging"))
                            .symbolSize(12)
                    }
                    if let selectedDate, let nearest = data.points.min(by: {
                        abs($0.reading.at.timeIntervalSince(selectedDate)) < abs($1.reading.at.timeIntervalSince(selectedDate))
                    }) {
                        RuleMark(x: .value("Selected reading", nearest.reading.at))
                            .foregroundStyle(.secondary.opacity(0.5))
                    }
                }
                .chartForegroundStyleScale(["Charging": Color.green, "Not charging": Color.blue])
                .chartYScale(domain: 0...100)
                .chartXScale(domain: data.domain)
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: BatteryGraphData.visibleDuration)
                .chartScrollPosition(x: $scrollPosition)
                .chartXSelection(value: $selectedDate)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .minute, count: 5)) { _ in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel(format: .dateTime.hour().minute())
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
                .accessibilityLabel("Battery percentage history. Scroll horizontally for older readings. Time labels every five minutes.")
                if let selectedDate, let nearest = data.points.min(by: {
                    abs($0.reading.at.timeIntervalSince(selectedDate)) < abs($1.reading.at.timeIntervalSince(selectedDate))
                }) {
                    Text("\(nearest.reading.at.formatted(date: .abbreviated, time: .standard)): \(nearest.reading.percent)% · \(nearest.reading.charging ? "Charging reported" : "Not charging reported")")
                        .font(.caption).monospacedDigit()
                }
                Text("Updates with each reading · time labels every 5 min. Turn off Follow latest to explore older readings. Gaps indicate missing data or a changed connection/state.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onAppear { scrollPosition = data.latestPosition }
        .onChange(of: readings.last?.at) { _, _ in
            if followLatest { scrollPosition = graph.latestPosition }
        }
        .onChange(of: followLatest) { _, value in
            if value { scrollPosition = graph.latestPosition }
        }
    }
}
