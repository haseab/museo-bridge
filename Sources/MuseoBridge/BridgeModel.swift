import AppKit
import Combine
import Foundation
import MuseoMac

@MainActor
final class BridgeModel: ObservableObject {
    let ring = MacRing()
    private let diagnostics = ConnectionDiagnostics()
    @Published var connectionEvents: [String] = []
    @Published var connectionElapsed = 0
    @Published var connectionNotice: String?
    private var connectionStartedAt: Date?

    @Published var batteryHistory = UserDefaults.standard.data(forKey: "batteryHistory.v1")
        .flatMap { try? JSONDecoder().decode(BatteryHistory.self, from: $0) } ?? BatteryHistory()
    let batteryArchive = BatteryArchive()
    private var batteryArchiveTask: Task<Void, Never>?
    private var acceptingBatteryReadings = true
    @Published var batteryArchiveRevision = 0
    @Published var batteryArchiveNotice: String?
    @Published var batterySession = UUID()
    @Published var batteryRefreshStarted: Date?
    @Published var batteryRefreshNotice: String?

    func batteryChargingStatus(at now: Date = Date()) -> String {
        guard let stamp = manager.batteryReadAt else { return "Charging status unknown" }
        guard manager.isConnected, !manager.isBatteryEstimate, now.timeIntervalSince(stamp) <= 180 else {
            return "Charging status unknown · reading is stale"
        }
        return manager.batteryIsCharging ? "Ring reports charging" : "Ring reports not charging"
    }

    func refreshBattery() {
        guard manager.isConnected, !firmwareBusy, batteryRefreshStarted == nil else { return }
        batteryRefreshStarted = Date()
        batteryRefreshNotice = nil
        recordConnectionEvent("Battery refresh requested")
        manager.readBatteryLevel()
    }

    private func captureBatteryReading(_ stamp: Date?) {
        guard acceptingBatteryReadings, let stamp, stamp == manager.batteryReadAt, manager.isConnected, !manager.isBatteryEstimate,
              let id = manager.connectedRingID, let percent = manager.batteryPercent else { return }
        if batteryHistory.record(ringID: id, percent: percent, charging: manager.batteryIsCharging,
                                 at: stamp, session: batterySession) {
            let reading = BatteryHistory.Reading(at: stamp, percent: percent, charging: manager.batteryIsCharging, session: batterySession)
            let previous = batteryArchiveTask
            batteryArchiveTask = Task { [weak self, batteryArchive] in
                await previous?.value
                do {
                    try await batteryArchive.append(ringID: id, reading: reading)
                    self?.batteryArchiveRevision += 1
                    self?.batteryArchiveNotice = nil
                } catch {
                    self?.batteryArchiveNotice = "Could not save battery history: \(error.localizedDescription)"
                }
            }
            recordConnectionEvent("Fresh battery: \(percent)%, charging=\(manager.batteryIsCharging)")
        }
        if let requested = batteryRefreshStarted, stamp >= requested {
            batteryRefreshStarted = nil
            batteryRefreshNotice = "Battery reading refreshed."
        }
    }

    @Published var preparingFirmware = false
    @Published var writingButtonMap = false
    @Published var buttonMapStatus: String?
    private var resumeRoutingAfterFirmware = false
    private var lastFirmwareProgressBucket = -1
    var firmware: MacFirmwareUpdater { ring.firmware }
    var firmwareBusy: Bool { preparingFirmware || firmware.phase.isBusy }
    var canUpdateFirmware: Bool {
        manager.isConnected && !firmwareBusy && !writingButtonMap && !holding &&
        !manager.ringIsRecordingOffline && !manager.isSyncingOffline &&
        MacBundledFirmware.isNewer(than: manager.firmwareVersion)
    }

    func updateFirmware() {
        guard canUpdateFirmware else { return }
        preparingFirmware = true
        resumeRoutingAfterFirmware = routing
        recordConnectionEvent("Firmware update requested for \(manager.deviceName): \(manager.firmwareVersion ?? "unknown") → \(MacBundledFirmware.imageVersion)")
        stop()
        Task { @MainActor in
            await dictation.shutDown()
            do { try microphone.restore() }
            catch {
                self.error = "Firmware update not started: could not restore microphone: \(error.localizedDescription)"
                preparingFirmware = false
                if resumeRoutingAfterFirmware { start() }
                return
            }
            guard manager.isConnected, !holding, !manager.ringIsRecordingOffline else {
                preparingFirmware = false
                error = "Firmware update not started: reconnect the ring and stop recording first."
                if resumeRoutingAfterFirmware { start() }
                return
            }
            firmware.resetIfSettled()
            firmware.start()
            preparingFirmware = false
        }
    }

    func setButtonAction(_ action: MacButtonAction, gesture: MacButtonGesture) {
        guard var map = manager.buttonMap else { return }
        map[gesture] = action
        writeButtonMap(map)
    }
    func setStreamMinutes(_ value: Int) {
        guard (1...30).contains(value), var map = manager.buttonMap else { return }
        map.streamMinutes = UInt8(value)
        writeButtonMap(map)
    }
    private func writeButtonMap(_ map: MacButtonMap) {
        guard !firmwareBusy, !writingButtonMap, manager.isConnected, !holding else { return }
        writingButtonMap = true
        buttonMapStatus = "Saving to the ring…"
        recordConnectionEvent("Button mapping requested: \(map.hex)")
        manager.setButtonMap(map) { [weak self] result in
            guard let self else { return }
            self.writingButtonMap = false
            switch result {
            case .saved: self.buttonMapStatus = "Saved and verified on the ring."
            case .refused(let why): self.buttonMapStatus = "Not saved: \(why)"
            case .rejected(let code): self.buttonMapStatus = String(format: "Ring rejected settings (0x%02X).", code)
            case .mismatch: self.buttonMapStatus = "The ring returned different settings. Read back before trying again."
            case .timedOut: self.buttonMapStatus = "The ring did not confirm the settings. Reconnect and read them back."
            }
            self.recordConnectionEvent("Button mapping: \(self.buttonMapStatus ?? "unknown")")
        }
    }

    var isConnecting: Bool { manager.hasActiveLink && !manager.isConnected }
    var connectionStatus: String {
        if let connectionNotice { return connectionNotice }
        if isConnecting { return "\(manager.connectionDetail) \(connectionElapsed)s / 20s" }
        return manager.connectionDetail
    }
    func recordConnectionEvent(_ message: String) {
        diagnostics.append(message)
        connectionEvents = diagnostics.recent
    }
    func showConnectionLogs() { NSWorkspace.shared.activateFileViewerSelecting([diagnostics.url]) }
    func copyConnectionLogs() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(connectionEvents.joined(separator: "\n"), forType: .string)
    }
    func cancelConnection() {
        guard !firmwareBusy else { return }
        dictation.abort()
        holding = false
        ring.disconnect()
        manager.stopPickerScan()
        connectionStartedAt = nil
        connectionNotice = "Cancelled. Automatic retries stopped. Choose Retry or Pair again when ready."
        recordConnectionEvent("User cancelled connection; saved ring retained")
    }
    func pairAgain() {
        guard !firmwareBusy else { return }
        cancelConnection()
        manager.forgetPreferredRing()
        connectionNotice = nil
        recordConnectionEvent("Cleared app’s saved ring selection; starting fresh scan. macOS pairing unchanged.")
        ring.scan()
    }
    func retryConnection() {
        guard !firmwareBusy else { return }
        connectionNotice = nil
        connectionStartedAt = Date()
        recordConnectionEvent("User requested retry")
        manager.reconnectPreferred()
    }
    @Published var devices: [OutputDevice] = []
    @Published var selectedOutput = ""
    @Published var routing = false
    @Published var gain: Float = 1
    @Published var level: Double = 0
    @Published var receivedSamples = 0
    @Published var holding = false
    @Published var error: String?
    @Published var lastAudio: Date?
    @Published var dictationStatus: String?
    @Published var automaticDictation = UserDefaults.standard.object(forKey: "automaticDictation") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(automaticDictation, forKey: "automaticDictation")
            audio.stop()
            if automaticDictation {
                if routing && holding { dictation.begin() }
            } else {
                dictation.abort()
                if routing && !dictation.isActive { startManualOutput() }
            }
        }
    }
    private let microphone = InputSwitch(read: SystemMicrophone.current, write: SystemMicrophone.select)
    private lazy var recordingRoute = RecordingRoute(
        selectInput: { [unowned self] in
            guard let device = self.devices.first(where: { $0.uid == self.selectedOutput }) else {
                throw BridgeError("The ring microphone is unavailable.")
            }
            try self.microphone.select(device.id)
        }, restoreInput: { [unowned self] in try self.microphone.restore() },
        startCapture: { try await SuperwhisperControl.start() },
        stopCapture: { try await SuperwhisperControl.stop() },
        startOutput: { [unowned self] in
            guard self.routing && self.automaticDictation else {
                throw BridgeError("Ring recording was cancelled.")
            }
            try self.startAudioOutput()
        }, stopOutput: { [unowned self] in self.audio.stop() })
    private lazy var dictation: RingDictation = {
        let controller = RingDictation(start: { [unowned self] in try await self.recordingRoute.begin() },
            stop: { [unowned self] in try await self.recordingRoute.finish() },
            output: { [weak self] samples in
                guard let self, self.routing else { throw BridgeError("Audio routing is off.") }
                do { try self.audio.enqueue(samples, gain: self.gain) }
                catch { self.stop(); throw error }
            }, queuedSeconds: { [weak self] in self?.audio.queuedSeconds ?? 0 })
        controller.onStatus = { [weak self] status in
            guard let self else { return }
            self.dictationStatus = status
            if status == nil && self.routing && !self.automaticDictation { self.startManualOutput() }
        }
        controller.onError = { [weak self] message in
            NSLog("Museo Bridge: dictation error: %@", message)
            self?.error = message
        }
        return controller
    }()
    private let audio = AudioOutput()
    private var startRoutingOnLaunch = true
    private var subscriptions: Set<AnyCancellable> = []

    var manager: MacRingManager { ring.manager }
    var latestRecording: URL? {
        guard let capture = manager.completedCaptures.last, let name = capture.wavFileName else { return nil }
        let url = MacRingManager.capturesDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    init() {
        recordConnectionEvent("Museo Bridge 0.4.1 launched; separate link and protocol-discovery deadlines (20s each), automatic reconnect off")
        let legacy = batteryHistory
        batteryArchiveTask = Task { [weak self, batteryArchive] in
            do {
                try await batteryArchive.migrate(legacy)
                if let id = self?.manager.preferredPeripheralID {
                    let recent = try await batteryArchive.recent(for: id, now: Date())
                    if let self, self.manager.preferredPeripheralID == id,
                       (recent.last?.at ?? .distantPast) >= (self.batteryHistory.readings.last?.at ?? .distantPast) {
                        var restored = BatteryHistory()
                        for reading in recent {
                            restored.record(ringID: id, percent: reading.percent, charging: reading.charging, at: reading.at, session: reading.session)
                        }
                        self.batteryHistory = restored
                    }
                }
                self?.batteryArchiveRevision += 1
            } catch {
                self?.batteryArchiveNotice = "Could not open battery history: \(error.localizedDescription)"
            }
        }
        recordConnectionEvent("Manufacturer Mac policy: connect by BLE scan; never request the media-control pairing bond (MuseoKit 0.4.0 fix)")
        firmware.$phase.receive(on: RunLoop.main).sink { [weak self] phase in
            guard let self else { return }
            self.objectWillChange.send()
            if case .sending(let progress) = phase {
                let bucket = Int(progress * 10)
                if bucket != self.lastFirmwareProgressBucket {
                    self.lastFirmwareProgressBucket = bucket
                    self.recordConnectionEvent("Firmware sending: \(Int(progress * 100))%")
                }
            } else {
                self.recordConnectionEvent("Firmware phase: \(phase)")
            }
            switch phase {
            case .success, .failed:
                if self.resumeRoutingAfterFirmware { self.resumeRoutingAfterFirmware = false; self.start() }
            default: break
            }
        }.store(in: &subscriptions)
        manager.$firmwareVersion.compactMap { $0 }.removeDuplicates().sink { [weak self] version in
            guard let self else { return }
            self.recordConnectionEvent("Verified ring reports firmware \(version); bundled \(MacBundledFirmware.imageVersion)")
        }.store(in: &subscriptions)
        manager.onConnectionDiagnostic = { [weak self] message in self?.recordConnectionEvent(message) }
        manager.$state.sink { [weak self] state in
            guard let self else { return }
            if state == .connecting { self.connectionStartedAt = Date(); self.connectionElapsed = 0 }
            else if state != .connected { self.connectionStartedAt = nil }
        }.store(in: &subscriptions)
        manager.$batteryReadAt.receive(on: RunLoop.main).sink { [weak self] stamp in
            self?.captureBatteryReading(stamp)
        }.store(in: &subscriptions)
        manager.$state.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] state in
            guard let self else { return }
            if state != .connected {
                self.batterySession = UUID()
                if self.batteryRefreshStarted != nil {
                    self.batteryRefreshStarted = nil
                    self.batteryRefreshNotice = "Ring disconnected before battery refresh finished."
                }
            }
        }.store(in: &subscriptions)
        manager.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        ring.onSamples = { [weak self] samples in self?.receive(samples) }
        ring.onHold = { [weak self] active in self?.holdChanged(active) }
        ring.onError = { [weak self] message in self?.error = message }
        BridgeWindowController.shared.attach(model: self)
        refreshDevices()
        Timer.publish(every: 1, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.refreshDevices()
            if let self, let requested = self.batteryRefreshStarted, Date().timeIntervalSince(requested) >= 12 {
                self.batteryRefreshStarted = nil
                self.batteryRefreshNotice = "No fresh battery reading received. Check the ring’s connection and try again."
                self.recordConnectionEvent("Battery refresh timed out after 12s")
            }
            if let self, let started = self.connectionStartedAt {
                self.connectionElapsed = Int(Date().timeIntervalSince(started))
            }
            if let last = self?.lastAudio, Date().timeIntervalSince(last) > 1 { self?.level = 0 }
        }.store(in: &subscriptions)
    }

    func scan() {
        guard !firmwareBusy else { return }
        if isConnecting { cancelConnection() }
        connectionNotice = nil
        error = nil
        ring.scan()
    }
    func connect(_ id: UUID) {
        guard !firmwareBusy else { return }
        connectionNotice = nil
        connectionStartedAt = Date()
        connectionElapsed = 0
        error = nil
        ring.connect(id)
    }
    func disconnect() { guard !firmwareBusy else { return }; stop(); cancelConnection() }

    private func holdChanged(_ active: Bool) {
        guard !firmwareBusy else { return }
        NSLog("Museo Bridge: ring hold %@", active ? "pressed" : "released")
        holding = active
        if active {
            if routing && automaticDictation { dictation.begin() }
        } else {
            level = 0
            dictation.end()
        }
    }

    func refreshDevices() {
        if dictation.isActive && !manager.hasActiveLink { dictation.abort(); holding = false }
        let available = AudioDevices.virtualOutputs()
        if devices != available { devices = available }
        if routing && !available.contains(where: { $0.uid == selectedOutput }) {
            stop()
            error = "The virtual microphone disconnected. Audio routing stopped."
        }
        if !available.contains(where: { $0.uid == selectedOutput }), !routing {
            selectedOutput = available.first(where: { $0.name.lowercased().contains("blackhole") })?.uid ?? available.first?.uid ?? ""
        }
        // Wait for BlackHole if its driver is still appearing during login.
        // Attempt once; manual Stop and failures must not be undone by polling.
        if !firmwareBusy, startRoutingOnLaunch,
           let blackHole = available.first(where: { $0.name.lowercased().contains("blackhole") }) {
            selectedOutput = blackHole.uid
            start()
        }
    }

    func start() {
        guard !firmware.phase.isBusy else { return }
        startRoutingOnLaunch = false
        guard let device = devices.first(where: { $0.uid == selectedOutput }) else {
            error = "Install a virtual audio device, then refresh the list."
            return
        }
        do {
            // Automatic mode is armed at launch, with no output engine until
            // the ring selects its input. Manual mode retains continuous routing.
            if !automaticDictation && !dictation.isActive { try audio.start(device: device) }
            routing = true
            if holding && automaticDictation { dictation.begin() }
            error = nil
            NSLog("Museo Bridge: audio routing started on %@", device.name)
        } catch { self.error = error.localizedDescription }
    }

    private func startAudioOutput() throws {
        guard let device = devices.first(where: { $0.uid == selectedOutput }) else {
            throw BridgeError("The ring microphone is unavailable.")
        }
        try audio.start(device: device)
    }

    private func startManualOutput() {
        do { try startAudioOutput() }
        catch { stop(); self.error = error.localizedDescription }
    }

    func stop() { startRoutingOnLaunch = false; dictation.abort(); routing = false; audio.stop() }

    func shutDown() async {
        acceptingBatteryReadings = false
        stop()
        await dictation.shutDown()
        await batteryArchiveTask?.value
        do { try microphone.restore() }
        catch { self.error = "Could not restore the microphone: \(error.localizedDescription)" }
    }

    private func receive(_ samples: [Int16]) {
        receivedSamples += samples.count
        lastAudio = Date()
        let sum = samples.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) }
        level = min(1, sqrt(sum / Double(max(1, samples.count))) * Double(gain) * 4)
        if routing {
            if automaticDictation || dictation.isActive { dictation.append(samples) }
            else {
                do { try audio.enqueue(samples, gain: gain) }
                catch { stop(); self.error = error.localizedDescription }
            }
        }
    }

    func openRecording() {
        if let url = latestRecording { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}
