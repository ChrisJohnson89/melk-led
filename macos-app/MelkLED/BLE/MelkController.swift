//
//  MelkController.swift
//  MelkLED
//
//  The single BLE owner for the whole app: one CBCentralManager acting as
//  central + peripheral delegate for every controller, plus the registry of
//  lights, groups and scenes the views read.
//
//  Connection lifecycle (mirrors melk_led/device.py):
//    connect -> discover fff0 -> find fff3 -> login (7E 07 83, 7E 04 04, ~1s
//    apart) -> ready. Known lights connect automatically at launch, and drop
//    outs reconnect with backoff while the user wants the light connected.
//
//  Transport: each device has a coalescing Outbox (see LightState.swift)
//  drained by a paced pump, so slider drags and fades never flood the radio
//  and the latest value always lands.
//
//  CBCentralManager is created with queue == nil, so every delegate callback
//  arrives on the main queue, matching this @MainActor type.
//

import Foundation
import CoreBluetooth
import SwiftUI

@MainActor
@Observable
final class MelkController: NSObject {

    private static let loginStepDelay: Duration = .seconds(1)
    private static let writeGap: Duration = .milliseconds(30)
    private static let connectTimeout: Duration = .seconds(12)
    private static let scanDuration: Duration = .seconds(8)

    private(set) var devices: [MelkDevice] = []
    private(set) var groups: [LightGroup] = []
    private(set) var scenes: [LightScene] = []
    private(set) var isScanning = false
    private(set) var bluetoothState: CBManagerState = .unknown
    /// Short-lived status line, e.g. "Found MELK-OA10". Clears itself.
    private(set) var notice: String?

    /// The colour sequence currently playing (see MelkController+Playback).
    var playing: PlayingScene?
    /// The pending sleep timer (see MelkController+Commands).
    var sleepTimer: SleepTimer?

    @ObservationIgnored var playbackTask: Task<Void, Never>?
    @ObservationIgnored var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    override init() {
        super.init()
        devices = DeviceStore.load().map { MelkDevice(id: $0.id, name: $0.name, state: $0.state) }
        groups = GroupStore.load()
        scenes = SceneStore.load()
        if !Storage.exists("scenes.json") { SceneStore.save(scenes) }
        central = CBCentralManager(delegate: self, queue: nil)
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveDevicesNow() }
        }
    }

    // MARK: - Lookup & settings

    func device(_ id: UUID) -> MelkDevice? {
        devices.first { $0.id == id }
    }

    var readyCount: Int { devices.filter(\.isReady).count }

    var autoConnect: Bool { UserDefaults.standard.object(forKey: SettingsKey.autoConnect) as? Bool ?? true }
    var useWhiteLEDs: Bool { UserDefaults.standard.object(forKey: SettingsKey.whiteLEDs) as? Bool ?? true }

    func post(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: - Scanning

    func startScan() {
        guard bluetoothState == .poweredOn else {
            post("Bluetooth is not available.")
            return
        }
        scanTask?.cancel()
        isScanning = true
        central.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: false,
        ])
        scanTask = Task { [weak self] in
            try? await Task.sleep(for: Self.scanDuration)
            guard !Task.isCancelled else { return }
            self?.stopScan()
        }
    }

    func stopScan() {
        scanTask?.cancel()
        scanTask = nil
        guard isScanning else { return }
        central.stopScan()
        isScanning = false
    }

    private func uniqueName(_ base: String) -> String {
        let taken = Set(devices.map(\.name))
        guard taken.contains(base) else { return base }
        var n = 2
        while taken.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }

    // MARK: - Connection lifecycle

    /// Connect (if not already) and keep reconnecting until `disconnect`.
    func connect(_ device: MelkDevice) {
        device.wantsConnection = true
        guard bluetoothState == .poweredOn,
              device.connection == .idle || device.connection == .unreachable else { return }
        if device.peripheral == nil,
           let p = central.retrievePeripherals(withIdentifiers: [device.id]).first {
            device.peripheral = p
        }
        guard let peripheral = device.peripheral else {
            markUnreachable(device, reason: "wasn't found. Check it has power, then scan.")
            return
        }
        peripheral.delegate = self
        device.connection = .connecting
        central.connect(peripheral, options: nil)
        device.connectTask?.cancel()
        device.connectTask = Task { [weak self] in
            try? await Task.sleep(for: Self.connectTimeout)
            guard !Task.isCancelled, let self, device.connection.isBusy else { return }
            self.central.cancelPeripheralConnection(peripheral)
            self.markUnreachable(device, reason: "isn't responding.")
        }
    }

    /// Drop the connection and stop reconnecting.
    func disconnect(_ device: MelkDevice) {
        device.wantsConnection = false
        device.connectTask?.cancel()
        device.outbox.removeAll()
        device.inflight.removeAll()
        device.connection = .idle
        if let peripheral = device.peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
    }

    private func markUnreachable(_ device: MelkDevice, reason: String) {
        if device.reconnectAttempts == 0 { post("\(device.name) \(reason)") }
        device.connection = .unreachable
        resetTransport(device)
        device.outbox.removeAll()
        scheduleReconnect(device)
    }

    private func resetTransport(_ device: MelkDevice) {
        device.writeCharacteristic = nil
        device.inflight.removeAll()
        device.isWriting = false
        device.brightnessSynced = false
        device.whiteLEDsVerified = false
    }

    /// Retry with exponential backoff (1s, 2s, 4s… capped at 60s).
    private func scheduleReconnect(_ device: MelkDevice) {
        guard device.wantsConnection else { return }
        let delay = min(60, 1 << min(device.reconnectAttempts, 6))
        device.reconnectAttempts += 1
        device.connectTask?.cancel()
        device.connectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, device.wantsConnection else { return }
            self.connect(device)
        }
    }

    /// A connection ended or failed. Reconnect if the user still wants it.
    private func handleDrop(_ peripheral: CBPeripheral) {
        guard let device = device(peripheral.identifier) else { return }
        resetTransport(device)
        // `.unreachable` means we cancelled on purpose and already scheduled a retry.
        guard device.connection != .unreachable else { return }
        device.connection = .idle
        scheduleReconnect(device)
    }

    private func beginLogin(_ device: MelkDevice, _ peripheral: CBPeripheral) {
        device.connection = .loggingIn
        Task { [weak self] in
            for frame in MelkProtocol.loginSequence {
                guard device.peripheral === peripheral, device.connection == .loggingIn,
                      let char = device.writeCharacteristic else { return }
                peripheral.writeValue(frame, for: char, type: .withoutResponse)
                try? await Task.sleep(for: Self.loginStepDelay)
            }
            guard let self, device.connection == .loggingIn, device.writeCharacteristic != nil else { return }
            device.connectTask?.cancel()
            device.connection = .ready
            device.reconnectAttempts = 0
            // Best guess at the white LEDs: lit if the app last left the strip
            // on in White mode with them in use.
            device.whiteLEDsOn = self.useWhiteLEDs && device.state.isOn && device.state.mode == .white
            self.pump(device)
        }
    }

    private func bluetoothDidPowerOn() {
        for p in central.retrievePeripherals(withIdentifiers: devices.map(\.id)) {
            device(p.identifier)?.peripheral = p
            p.delegate = self
        }
        for device in devices where autoConnect || !device.outbox.isEmpty {
            connect(device)
        }
        startScan()
    }

    private func bluetoothDidGoAway() {
        isScanning = false
        for device in devices {
            device.connectTask?.cancel()
            device.connection = .idle
            resetTransport(device)
        }
    }

    // MARK: - Transport

    /// Record commands in each device's state and queue them for the strip,
    /// connecting first where needed. Lighting a strip that is off powers it
    /// on, and the first lit command after a connect also syncs brightness.
    func send(_ commands: [LightCommand], to targets: [MelkDevice]) {
        for device in targets {
            for command in commands {
                if command.turnsOn && !device.state.isOn {
                    device.outbox.push(.power(true))
                    device.state.isOn = true
                    if command.slot != .mode { device.outbox.push(device.state.modeCommand) }
                }
                device.state.apply(command)
                device.outbox.push(command)
                if command.slot == .brightness { device.brightnessSynced = true }
                // Power off clears the white LEDs, so powering on re-applies the mode.
                if command == .power(true) { device.outbox.push(device.state.modeCommand) }
            }
            if device.state.isOn && !device.brightnessSynced {
                device.outbox.push(.brightness(device.state.brightness))
                device.brightnessSynced = true
            }
            deliver(device)
        }
        scheduleSave()
    }

    /// Queue a command without touching the recorded state (identify blinks,
    /// sleep-timer fades), so the next real command restores the look.
    func transmit(_ command: LightCommand, to device: MelkDevice) {
        device.outbox.push(command)
        deliver(device)
    }

    private func deliver(_ device: MelkDevice) {
        switch device.connection {
        case .ready: pump(device)
        case .idle, .unreachable: connect(device)
        case .connecting, .loggingIn: break  // flushed once ready
        }
    }

    /// Write the next frame (finishing a multi-frame command first), then
    /// wait `writeGap` before the next one.
    private func pump(_ device: MelkDevice) {
        guard device.connection == .ready, !device.isWriting,
              let peripheral = device.peripheral,
              let char = device.writeCharacteristic,
              peripheral.canSendWriteWithoutResponse else { return }
        if device.inflight.isEmpty, let command = device.outbox.pop() {
            device.inflight = frames(for: command, on: device)
        }
        guard !device.inflight.isEmpty else { return }
        peripheral.writeValue(device.inflight.removeFirst(), for: char, type: .withoutResponse)
        device.isWriting = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.writeGap)
            device.isWriting = false
            self?.pump(device)
        }
    }

    private func frames(for command: LightCommand, on device: MelkDevice) -> [Data] {
        command.frames(useWhiteLEDs: useWhiteLEDs,
                       whiteLEDsOn: &device.whiteLEDsOn,
                       whiteLEDsVerified: &device.whiteLEDsVerified)
    }

    // MARK: - Lights

    func rename(_ device: MelkDevice, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        device.name = trimmed
        saveDevicesNow()
    }

    /// Remove a light from the app (it reappears if found by a later scan).
    func forget(_ device: MelkDevice) {
        stopPlayback(touching: [device])
        disconnect(device)
        devices.removeAll { $0.id == device.id }
        for i in groups.indices { groups[i].memberIDs.removeAll { $0 == device.id } }
        GroupStore.save(groups)
        saveDevicesNow()
    }

    func moveDevices(from source: IndexSet, to destination: Int) {
        devices.move(fromOffsets: source, toOffset: destination)
        saveDevicesNow()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveDevicesNow()
        }
    }

    func saveDevicesNow() {
        saveTask?.cancel()
        DeviceStore.save(devices.map(\.stored))
    }

    // MARK: - Groups

    /// Devices belonging to a group, in sidebar order.
    func members(of group: LightGroup) -> [MelkDevice] {
        devices.filter { group.memberIDs.contains($0.id) }
    }

    /// Create or update a group (matched by id), dropping unknown member IDs.
    func saveGroup(_ group: LightGroup) {
        var cleaned = group
        cleaned.name = cleaned.name.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.memberIDs = cleaned.memberIDs.filter { device($0) != nil }
        guard !cleaned.name.isEmpty else { return }
        if let idx = groups.firstIndex(where: { $0.id == cleaned.id }) {
            groups[idx] = cleaned
        } else {
            groups.append(cleaned)
        }
        GroupStore.save(groups)
    }

    func deleteGroup(_ group: LightGroup) {
        groups.removeAll { $0.id == group.id }
        GroupStore.save(groups)
    }

    func moveGroups(from source: IndexSet, to destination: Int) {
        groups.move(fromOffsets: source, toOffset: destination)
        GroupStore.save(groups)
    }

    // MARK: - Scenes

    /// Create or update a scene (matched by id).
    func saveScene(_ scene: LightScene) {
        var cleaned = scene
        cleaned.name = cleaned.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.name.isEmpty else { return }
        if let idx = scenes.firstIndex(where: { $0.id == cleaned.id }) {
            scenes[idx] = cleaned
        } else {
            scenes.append(cleaned)
        }
        SceneStore.save(scenes)
    }

    func duplicateScene(_ scene: LightScene) {
        var copy = scene
        copy.id = UUID()
        copy.name = "\(scene.name) Copy"
        if let idx = scenes.firstIndex(where: { $0.id == scene.id }) {
            scenes.insert(copy, at: idx + 1)
        } else {
            scenes.append(copy)
        }
        SceneStore.save(scenes)
    }

    func deleteScene(_ scene: LightScene) {
        if playing?.sceneID == scene.id { stopPlayback() }
        scenes.removeAll { $0.id == scene.id }
        SceneStore.save(scenes)
    }
}

// MARK: - CBCentralManagerDelegate
//
// The central is created with `queue: nil`, so every delegate callback is
// delivered on the main queue. The methods are `nonisolated` to satisfy the
// protocol, then re-enter the main actor via `assumeIsolated`.

extension MelkController: CBCentralManagerDelegate {

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            bluetoothState = central.state
            if central.state == .poweredOn {
                bluetoothDidPowerOn()
            } else {
                bluetoothDidGoAway()
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
            guard let advName else { return }
            let upper = advName.uppercased()
            guard MelkProtocol.namePrefixes.contains(where: { upper.hasPrefix($0) }) else { return }
            let rssi = RSSI.intValue == 127 ? nil : RSSI.intValue  // 127 = unavailable

            peripheral.delegate = self
            if let existing = device(peripheral.identifier) {
                existing.peripheral = peripheral
                existing.rssi = rssi ?? existing.rssi
                if existing.connection == .unreachable, existing.wantsConnection {
                    existing.reconnectAttempts = 0
                    connect(existing)  // it's back in range
                }
            } else {
                let device = MelkDevice(id: peripheral.identifier, name: uniqueName(advName))
                device.peripheral = peripheral
                device.rssi = rssi
                devices.append(device)
                saveDevicesNow()
                post("Found \(device.name).")
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard device(peripheral.identifier) != nil else { return }
            peripheral.discoverServices([CBUUID(string: MelkProtocol.serviceUUID)])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated { handleDrop(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated { handleDrop(peripheral) }
    }
}

// MARK: - CBPeripheralDelegate

extension MelkController: CBPeripheralDelegate {

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let service = peripheral.services?.first else {
                central.cancelPeripheralConnection(peripheral)  // -> handleDrop -> retry
                return
            }
            peripheral.discoverCharacteristics(
                [CBUUID(string: MelkProtocol.writeCharacteristicUUID)], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        MainActor.assumeIsolated {
            guard let device = device(peripheral.identifier) else { return }
            let writeUUID = CBUUID(string: MelkProtocol.writeCharacteristicUUID)
            guard error == nil,
                  let char = service.characteristics?.first(where: { $0.uuid == writeUUID }) else {
                central.cancelPeripheralConnection(peripheral)
                return
            }
            device.writeCharacteristic = char
            beginLogin(device, peripheral)
        }
    }

    nonisolated func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            if let device = device(peripheral.identifier) { pump(device) }
        }
    }
}
