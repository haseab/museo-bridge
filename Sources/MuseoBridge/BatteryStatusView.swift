import SwiftUI

struct BatteryStatusView: View {
    @ObservedObject var model: BridgeModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(model.batteryChargingStatus(at: context.date), systemImage: model.manager.batteryIsCharging ? "battery.100percent.bolt" : "battery.50percent")
                        .font(.callout)
                    Spacer()
                    Button(model.batteryRefreshStarted == nil ? "Refresh battery" : "Refreshing…") { model.refreshBattery() }
                        .disabled(!model.manager.isConnected || model.firmwareBusy || model.batteryRefreshStarted != nil)
                }
                if let stamp = model.manager.batteryReadAt {
                    let seconds = max(0, Int(context.date.timeIntervalSince(stamp)))
                    Text("\(model.manager.isBatteryEstimate || !model.manager.isConnected ? "Last known reading" : "Last updated"): \(seconds < 60 ? "\(seconds)s" : "\(seconds / 60) min") ago")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Waiting for the ring’s first battery reading.").font(.caption).foregroundStyle(.secondary)
                }
                if model.manager.isConnected && !model.manager.isBatteryEstimate {
                    Text(model.batteryHistory.trend(now: context.date, ringID: model.manager.connectedRingID, session: model.batterySession))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let note = model.batteryRefreshNotice { Text(note).font(.caption).foregroundStyle(.secondary) }
                if let note = model.batteryArchiveNotice { Text(note).font(.caption).foregroundStyle(.orange) }
                if let id = model.manager.connectedRingID ?? model.manager.preferredPeripheralID {
                    BatteryHistoryChart(archive: model.batteryArchive, ringID: id, revision: model.batteryArchiveRevision, now: context.date)
                }
                if model.batteryHistory.ringID == model.manager.connectedRingID ||
                    model.batteryHistory.ringID == model.manager.preferredPeripheralID,
                   !model.batteryHistory.readings.isEmpty {
                    DisclosureGroup("Recent battery readings") {
                        ForEach(Array(model.batteryHistory.readings.suffix(8).reversed()), id: \.at) { reading in
                            HStack {
                                Text(reading.at, style: .time)
                                Spacer()
                                Text("\(reading.percent)% · \(reading.charging ? "Charging reported" : "Not charging reported")")
                            }.font(.caption).monospacedDigit()
                        }
                    }.font(.caption)
                }
                Text("Charging status and percentages come from the ring. Nav cautioned that battery readings on older bc51 rings may differ with this firmware.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

}
