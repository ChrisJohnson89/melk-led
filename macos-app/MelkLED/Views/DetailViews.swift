//
//  DetailViews.swift
//  MelkLED
//
//  Thin adapters that point ControlPanel at a light, a group, or all lights,
//  and add the actions that only make sense for each.
//

import SwiftUI

struct DeviceDetailView: View {
    @Environment(MelkController.self) private var controller
    let device: MelkDevice

    var body: some View {
        ControlPanel(title: device.name, subtitle: subtitle,
                     statusColor: device.connection.color, devices: [device]) {
            Button {
                controller.identify(device)
            } label: {
                Image(systemName: "dot.radiowaves.left.and.right")
            }
            .help("Identify: blink this light")

            Menu {
                DeviceMenuItems(device: device)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .id(device.id)
    }

    private var subtitle: String {
        [device.connection.label, device.signalLabel].compactMap { $0 }.joined(separator: " · ")
    }
}

struct GroupDetailView: View {
    @Environment(MelkController.self) private var controller
    @Environment(Router.self) private var router
    let group: LightGroup

    var body: some View {
        let members = controller.members(of: group)
        if members.isEmpty {
            ContentUnavailableView {
                Label(group.name, systemImage: "square.grid.2x2")
            } description: {
                Text("This group has no lights yet.")
            } actions: {
                Button("Edit Group…") { router.edit(group) }
            }
        } else {
            ControlPanel(title: group.name, subtitle: subtitle(members), devices: members) {
                Button("Edit…") { router.edit(group) }
            }
            .id(group.id)
        }
    }

    private func subtitle(_ members: [MelkDevice]) -> String {
        let ready = members.filter(\.isReady).count
        return "\(members.count) light\(members.count == 1 ? "" : "s") · \(ready) connected"
    }
}

struct AllLightsDetailView: View {
    @Environment(MelkController.self) private var controller

    var body: some View {
        let devices = controller.devices
        if devices.isEmpty {
            ContentUnavailableView {
                Label("No Lights Yet", systemImage: "lightbulb.slash")
            } description: {
                Text("MelkLED looks for MELK and ELK-BLEDOM controllers nearby. Make sure your strips have power, then scan.")
            } actions: {
                Button("Scan for Lights") { controller.startScan() }
                    .disabled(controller.isScanning || controller.bluetoothState != .poweredOn)
            }
        } else {
            ControlPanel(title: "All Lights",
                         subtitle: "\(devices.count) light\(devices.count == 1 ? "" : "s") · \(controller.readyCount) connected",
                         devices: devices) {
                EmptyView()
            }
        }
    }
}
