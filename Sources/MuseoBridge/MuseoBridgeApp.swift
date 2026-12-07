import AppKit
import SwiftUI
import MuseoMac

@main
struct MuseoBridgeApp: App {
    @NSApplicationDelegateAdaptor(BridgeApplicationDelegate.self) private var delegate
    @StateObject private var model = BridgeModel()

    init() {
        if CommandLine.arguments.contains("--check-firmware-package") {
            do { print(try MacRing.verifyFirmwarePackage()); exit(0) }
            catch { fputs("Firmware verification failed: \(error)\n", stderr); exit(1) }
        }
        // Command-line verification avoids opening windows or starting Bluetooth.
        if let index = CommandLine.arguments.firstIndex(of: "--check-audio-fixture"),
           CommandLine.arguments.count > index + 1 {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
                let sizeIndex = CommandLine.arguments.firstIndex(of: "--chunk-size")
                let size = sizeIndex.flatMap { $0 + 1 < CommandLine.arguments.count ? Int(CommandLine.arguments[$0 + 1]) : nil } ?? 180
                guard size > 0 else { throw BridgeError("Chunk size must be positive.") }
                let notifications = stride(from: 0, to: data.count, by: size).map { offset -> Data in
                    let payload = Data(data[offset..<min(offset + size, data.count)])
                    return CommandLine.arguments.contains("--fixture-headers") ? Data([0, 0, 0, 0]) + payload : payload
                }
                guard let samples = MacRing.decodeFixture(notifications), samples.count > 8_000 else {
                    throw BridgeError("Live Opus decoder did not produce enough audio.")
                }
                let rms = sqrt(samples.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) } / Double(samples.count))
                guard rms > 0.005 && rms < 0.9 else { throw BridgeError("Decoded fixture level is invalid: \(rms)") }
                print("Live decoder passed: \(samples.count) samples, RMS \(rms)")
                exit(0)
            } catch { fputs("Audio verification failed: \(error)\n", stderr); exit(1) }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            BridgeMenu(model: model)
        } label: {
            Image(nsImage: MenuBarIndicator.image(routing: model.routing, holding: model.holding))
                .accessibilityLabel(MenuBarIndicator.description(routing: model.routing, holding: model.holding))
                .help(MenuBarIndicator.description(routing: model.routing, holding: model.holding))
        }
        .menuBarExtraStyle(.menu)
    }
}

/// Opening the already-running menu-bar app from Finder should reveal its controls.
@MainActor
final class BridgeApplicationDelegate: NSObject, NSApplicationDelegate {
    private var terminating = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = BridgeWindowController.shared.activeModel else { return .terminateNow }
        guard !model.firmwareBusy else { BridgeWindowController.shared.show(model: model); return .terminateCancel }
        if !terminating {
            terminating = true
            Task {
                await model.shutDown()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        BridgeWindowController.shared.reopen()
        return true
    }
}

/// Keep one on-demand control window; closing it never stops the shared model.
@MainActor
final class BridgeWindowController {
    static let shared = BridgeWindowController()
    private var window: NSWindow?
    private weak var model: BridgeModel?

    var activeModel: BridgeModel? { model }
    func attach(model: BridgeModel) { self.model = model }
    func reopen() { if let model { show(model: model) } }

    func show(model: BridgeModel) {
        attach(model: model)
        if window == nil {
            let controller = NSHostingController(rootView: BridgeView(model: model))
            let window = NSWindow(contentViewController: controller)
            window.title = "Museo Bridge"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("MuseoBridgeControls")
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct BridgeMenu: View {
    @ObservedObject var model: BridgeModel

    var body: some View {
        Text(model.manager.isConnected ? model.manager.deviceName : "Ring disconnected")
        if model.manager.isConnected, let battery = model.manager.batteryPercent {
            Text("Battery: \(battery)%")
            Text(model.batteryChargingStatus())
        }
        if model.holding {
            Text(model.routing ? "Recording ring audio" : "Routing required: choose Start routing")
        }
        if model.firmwareBusy { Text("Firmware update in progress") }
        Text(model.routing ? "Audio routing on" : "Audio routing off")
        if let status = model.dictationStatus { Text(status) }
        if let error = model.error { Text(error) }
        Divider()
        Button("Show Museo Bridge…") { BridgeWindowController.shared.show(model: model) }
        Button(model.routing ? "Stop routing" : "Start routing") {
            if model.routing { model.stop() } else { model.start() }
        }.disabled(model.firmwareBusy || (!model.routing && model.selectedOutput.isEmpty))
        if model.isConnecting || model.manager.state == .scanning {
            Button("Cancel connection") { model.cancelConnection() }
        }
        Button("Show connection logs…") { model.showConnectionLogs() }
        if !model.manager.isConnected {
            Button("Find ring…") {
                model.scan()
                BridgeWindowController.shared.show(model: model)
            }
        }
        Toggle("Ring controls Superwhisper", isOn: $model.automaticDictation).disabled(model.firmwareBusy)
        Button("Show latest WAV") { model.openRecording() }.disabled(model.latestRecording == nil)
        Divider()
        Button("Quit Museo Bridge") { NSApplication.shared.terminate(nil) }.disabled(model.firmwareBusy)
    }

}

struct BridgeView: View {
    @ObservedObject var model: BridgeModel

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.circle.fill").font(.system(size: 38)).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Museo Bridge").font(.title2.bold())
                    Text("Your ring, connected to Superwhisper.").foregroundStyle(.secondary)
                }
                Spacer()
                Text("PREVIEW").font(.caption2.bold()).foregroundStyle(.secondary)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(model.manager.isConnected ? model.manager.deviceName : "Connect your ring", systemImage: "circle.circle")
                            .font(.headline)
                        Spacer()
                        if model.manager.isConnected {
                            if let battery = model.manager.batteryPercent { Text("\(battery)%").foregroundStyle(.secondary) }
                            Button("Disconnect") { model.disconnect() }
                        } else if model.isConnecting || model.manager.state == .scanning {
                            Button("Cancel") { model.cancelConnection() }
                        } else {
                            Button("Find ring") { model.scan() }
                        }
                    }
                    Text(connectionText).font(.callout).foregroundStyle(.secondary)
                    BatteryStatusView(model: model)
                    if model.manager.needsHardRepair {
                        Label("Pairing needs attention. Stop retrying and pair the ring again.", systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.orange)
                    } else if model.manager.isBondLinking {
                        Text("Waiting for Bluetooth pairing. Accept the macOS prompt if it appears.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let failure = model.manager.lastConnectionError {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.orange).textSelection(.enabled)
                        Text("Mac audio uses a Bluetooth connection without a pairing bond. Start fresh clears this app’s saved ring selection and scans again. If the link still drops, follow the manufacturer’s ring recovery instructions.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !model.manager.isConnected {
                        HStack {
                            Button("Retry") { model.retryConnection() }.disabled(model.isConnecting)
                            Button("Start fresh") { model.pairAgain() }
                        }
                    }
                    DisclosureGroup("Connection diagnostics") {
                        VStack(alignment: .leading, spacing: 6) {
                            ScrollView {
                                Text(model.connectionEvents.suffix(30).joined(separator: "\n"))
                                    .font(.system(size: 10, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                            }.frame(height: 140)
                            HStack {
                                Button("Copy logs") { model.copyConnectionLogs() }
                                Button("Show log file") { model.showConnectionLogs() }
                            }
                        }
                    }.font(.caption)
                    if !model.manager.hasActiveLink {
                        ForEach(model.manager.discoveredRings) { ring in
                            HStack {
                                Text(ring.name)
                                Spacer()
                                Text("\(ring.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                                Button("Connect") { model.connect(ring.id) }
                            }
                        }
                    }
                }.padding(8)
                .disabled(model.firmwareBusy)
            }
            FirmwareControls(model: model, updater: model.firmware)
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Audio to Superwhisper", systemImage: "mic").font(.headline)
                    if model.devices.isEmpty {
                        Text("Install BlackHole 2ch to make the ring’s audio available as a microphone.")
                            .font(.callout).foregroundStyle(.secondary)
                        HStack {
                            Link("Get BlackHole", destination: URL(string: "https://existential.audio/blackhole/")!)
                            Spacer()
                            Button("Refresh") { model.refreshDevices() }
                        }
                    } else {
                        Picker("Virtual microphone", selection: $model.selectedOutput) {
                            ForEach(model.devices) { device in Text(device.name).tag(device.uid) }
                        }.disabled(model.routing)
                        Text(model.automaticDictation ? "Set Superwhisper to Use system default. Hold to switch to the ring and record; release to stop and restore your microphone." : "Choose the same device in Superwhisper. Use your usual shortcut, then hold the ring and speak.")
                            .font(.callout).foregroundStyle(.secondary)
                        HStack {
                            Button(model.routing ? "Stop routing" : "Start routing") {
                                if model.routing { model.stop() } else { model.start() }
                            }.buttonStyle(.borderedProminent)
                            Text(model.routing ? "Audio routing on" : "Audio routing off").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Ring controls Superwhisper", isOn: $model.automaticDictation).disabled(model.firmwareBusy)
                    if let status = model.dictationStatus { Text(status).font(.callout).foregroundStyle(.secondary) }
                    HStack {
                        Text("Gain").font(.callout)
                        Slider(value: $model.gain, in: 1...4)
                        Text(String(format: "%.1f×", model.gain)).monospacedDigit().frame(width: 40)
                    }
                    if model.holding && !model.routing {
                        Label("Start routing to send ring audio to Superwhisper.", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(.orange)
                    }
                    ProgressView(value: model.level).tint(.green).accessibilityLabel("Ring audio level")
                    Text(model.holding ? "Receiving ring audio…" : "\(String(format: "%.1f", Double(model.receivedSamples) / 16_000)) seconds received")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }.padding(8)
                .disabled(model.firmwareBusy)
            }
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
                    .textSelection(.enabled)
            }
            HStack {
                Text("Live holds are also saved locally as WAV files. Ring memory stays untouched.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Show latest WAV") { model.openRecording() }.disabled(model.latestRecording == nil)
            }
        }.padding(24).frame(width: 540)
        }.frame(width: 540, height: 680)
    }

    private var connectionText: String {
        model.connectionStatus
    }
}
