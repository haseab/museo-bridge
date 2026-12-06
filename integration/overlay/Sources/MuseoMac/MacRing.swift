import Combine
import Foundation
import MuseoCore
import MuseoFirmware
import iOSMcuManagerLibrary

/// macOS entry point into the existing ring implementation. The app never speaks GATT.
/// Offline sync and clearing are disabled; this client consumes live holds only.
public final class MacRing: ObservableObject {
    public let manager: RingBLEManager
    @MainActor public let firmware: RingFirmwareUpdater
    public var onSamples: (([Int16]) -> Void)?
    public var onHold: ((Bool) -> Void)?
    public var onError: ((String) -> Void)?
    private let decodeQueue = DispatchQueue(label: "museo.mac.decode", qos: .userInitiated)
    private var decoder: LiveOpusStream?

    @MainActor public init() {
        let manager = RingBLEManager()
        self.manager = manager
        self.firmware = RingFirmwareUpdater()
        self.firmware.attach(manager)
        manager.automaticallyReconnect = false
        manager.connectionTimeout = 20
        manager.autoSyncOfflineRecordings = false
        manager.autoClearRingStorage = false
        manager.suppressMuseCardCaptures = false
        manager.endLiveCaptureOnRecordingStopped = true
        manager.addAudioTap(id: "museo.mac.audio") { [weak self] packet, begins in
            guard let self else { return }
            if begins { self.onHold?(true) }
            self.decodeQueue.async {
                if begins || self.decoder == nil {
                    self.decoder = LiveOpusStream()
                    if self.decoder == nil {
                        DispatchQueue.main.async { self.onError?("The system Opus decoder could not start.") }
                    }
                }
                if let samples = self.decoder?.append(packet), !samples.isEmpty {
                    DispatchQueue.main.async { self.onSamples?(samples) }
                }
            }
        }
        manager.onCaptureStateChange = { [weak self] active, _ in
            guard !active, let self else { return }
            // Serialize end after every decoded packet; no final samples get lost.
            self.decodeQueue.async {
                self.decoder = nil
                DispatchQueue.main.async { self.onHold?(false) }
            }
        }
    }

    /// Read-only packaging check: exercise the same Nordic package parser used by OTA.
    @MainActor public static func verifyFirmwarePackage() throws -> String {
        guard let url = BundledFirmware.packageURL else { throw NSError(domain: "MuseoFirmware", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bundled firmware is missing"]) }
        _ = try McuMgrPackage(from: url)
        return "Firmware package parsed: \(BundledFirmware.imageVersion) at \(url.path)"
    }

    public func scan() { manager.scan() }
    public func connect(_ id: UUID) { manager.connect(ringID: id) }
    public func disconnect() { manager.disconnect() }

    /// Exercises the actual live decoder with a captured BLE payload fixture.
    /// No Bluetooth connection or changes to a ring are made.
    public static func decodeFixture(_ notifications: [Data]) -> [Int16]? {
        guard let decoder = LiveOpusStream() else { return nil }
        return notifications.flatMap { decoder.append($0) }
    }
}

public typealias MacRingManager = RingBLEManager

public typealias MacFirmwareUpdater = RingFirmwareUpdater
public typealias MacBundledFirmware = BundledFirmware
public typealias MacButtonMap = RingButtonMap
public typealias MacButtonAction = RingButtonAction
public typealias MacButtonGesture = RingButtonGesture
