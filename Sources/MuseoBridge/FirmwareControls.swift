import SwiftUI
import MuseoMac

struct FirmwareControls: View {
    @ObservedObject var model: BridgeModel
    @ObservedObject var updater: MacFirmwareUpdater
    @State private var confirmUpdate = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Ring firmware", systemImage: "arrow.down.circle").font(.headline)
                Text("Installed: \(model.manager.firmwareVersion ?? "not read yet") · Available: \(MacBundledFirmware.imageVersion) (\(MacBundledFirmware.version))")
                    .font(.callout).foregroundStyle(.secondary)
                if updater.phase.isBusy || model.preparingFirmware {
                    ProgressView(value: progress)
                    Text(model.preparingFirmware ? "Stopping audio and restoring your microphone…" : updater.status)
                    Text("Keep the ring nearby. Leave Bridge open until the update finishes.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    switch updater.phase {
                    case .failed(let why):
                        Label(why, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    case .success:
                        Text(model.manager.firmwareVersion == MacBundledFirmware.imageVersion ? "Firmware verified on the ring." : "Upload finished. Reconnecting to verify the ring’s version…")
                    default: EmptyView()
                    }
                    Button("Update to \(MacBundledFirmware.imageVersion)…") { confirmUpdate = true }
                        .disabled(!model.canUpdateFirmware)
                    Text("Disconnect other ring apps first. Keep the ring charged and nearby; use its charger if available.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Install firmware \(MacBundledFirmware.imageVersion) on \(model.manager.deviceName)?", isPresented: $confirmUpdate) {
            Button("Install firmware") { model.updateFirmware() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is Nav’s 11.18 firmware for the nRF54L15 ring. Nav notes that your older bc51 may show different battery readings. Audio will pause while it updates and restarts. Keep other devices disconnected.")
        }
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Ring buttons", systemImage: "hand.tap").font(.headline)
                if let map = model.manager.buttonMap {
                    ForEach([MacButtonGesture.click, .doubleClick, .tripleClick, .fourClicks], id: \.rawValue) { gesture in
                        Picker(gesture.clicks == 1 ? "Single click" : "\(gesture.clicks) clicks", selection: Binding(
                            get: { map[gesture]?.rawValue ?? 255 },
                            set: { value in
                                guard let action = MacButtonAction(rawValue: value) else { return }
                                model.setButtonAction(action, gesture: gesture)
                            })) {
                            if map[gesture] == nil { Text("Unknown (keep current)").tag(UInt8(255)) }
                            ForEach(MacButtonAction.allCases, id: \.rawValue) { action in
                                Text(actionName(action)).tag(action.rawValue)
                            }
                        }
                    }
                    if map.slots.prefix(4).contains(MacButtonAction.stream.rawValue) {
                        Picker("Stream stops after", selection: Binding(get: { Int(map.streamMinutes) }, set: { model.setStreamMinutes($0) })) {
                            ForEach(1...30, id: \.self) { Text("\($0) min").tag($0) }
                        }
                        Text("Click to start streaming; click again to stop. Hold still streams while pressed.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let note = model.buttonMapStatus { Text(note).font(.caption).textSelection(.enabled) }
                } else {
                    Text(model.manager.supportsButtonMap ? "Waiting for the ring’s button settings…" : "Firmware 1.73 or later enables button mapping.")
                        .font(.callout).foregroundStyle(.secondary)
                    if model.manager.supportsButtonMap { Button("Read button settings") { model.manager.requestButtonMap() } }
                }
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .disabled(model.firmwareBusy || model.writingButtonMap || !model.manager.isConnected || model.holding)
        }
    }

    private var progress: Double? {
        if case .sending(let value) = updater.phase { return value }
        return nil
    }
    private func actionName(_ action: MacButtonAction) -> String {
        switch action {
        case .none: return "Nothing"
        case .playPause: return "Play / Pause"
        case .nextTrack: return "Next track"
        case .memory: return "Record to ring memory"
        case .stream: return "Stream to Mac"
        }
    }
}
