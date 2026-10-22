//
//  MelkDevice.swift
//  MelkLED
//
//  Observable model for one MELK controller: its identity, connection state,
//  and the app's record of what the strip shows. The CoreBluetooth work lives
//  in MelkController; the wiring it needs per device is kept here but hidden
//  from observation so views only redraw for things they display.
//

import Foundation
import CoreBluetooth
import SwiftUI

@MainActor
@Observable
final class MelkDevice: Identifiable {

    enum Connection: Equatable {
        case idle
        case connecting
        case loggingIn
        case ready
        case unreachable

        var label: String {
            switch self {
            case .idle: return "Not connected"
            case .connecting: return "Connecting…"
            case .loggingIn: return "Logging in…"
            case .ready: return "Connected"
            case .unreachable: return "Unreachable"
            }
        }

        var color: Color {
            switch self {
            case .idle: return .secondary
            case .connecting, .loggingIn: return .orange
            case .ready: return .green
            case .unreachable: return .red
            }
        }

        var isBusy: Bool { self == .connecting || self == .loggingIn }
    }

    /// Stable CoreBluetooth peripheral identifier (per-Mac UUID).
    let id: UUID

    var name: String
    var state: LightState
    var connection: Connection = .idle
    /// Signal strength from the most recent scan, if seen this session.
    var rssi: Int?

    // --- Transport, owned by MelkController ---
    @ObservationIgnored var peripheral: CBPeripheral?
    @ObservationIgnored var writeCharacteristic: CBCharacteristic?
    @ObservationIgnored var outbox = Outbox()
    /// Remaining frames of a multi-frame command, written before the next pop.
    @ObservationIgnored var inflight: [Data] = []
    @ObservationIgnored var isWriting = false
    /// Whether the strip's white LEDs are lit. Only power off clears them, so
    /// leaving White mode costs a quick power cycle. `whiteLEDsVerified` is
    /// false until the app itself has switched them on this connection; until
    /// then White mode re-sends the switch in case the guess is wrong.
    @ObservationIgnored var whiteLEDsOn = false
    @ObservationIgnored var whiteLEDsVerified = false
    /// Hardware brightness is unknown after each connect; the first command
    /// that lights the strip also pushes the app's brightness so they agree.
    @ObservationIgnored var brightnessSynced = false
    /// The user wants this light connected; drives automatic reconnects.
    @ObservationIgnored var wantsConnection = false
    @ObservationIgnored var reconnectAttempts = 0
    @ObservationIgnored var connectTask: Task<Void, Never>?

    init(id: UUID, name: String, state: LightState = LightState()) {
        self.id = id
        self.name = name
        self.state = state
    }

    var isReady: Bool { connection == .ready }
    var shortID: String { String(id.uuidString.prefix(8)) }

    var signalLabel: String? {
        guard let rssi else { return nil }
        switch rssi {
        case (-65)...: return "Strong signal"
        case (-80)..<(-65): return "Fair signal"
        default: return "Weak signal"
        }
    }

    var stored: StoredDevice { StoredDevice(id: id, name: name, state: state) }
}
