//
//  ContentView.swift
//  MelkLED
//
//  Main window: a sidebar (All Lights, Groups, Lights) with inline power
//  switches, and a detail pane with the control panel for the selection.
//  Sheets and alerts live here, driven by the Router.
//

import SwiftUI
import CoreBluetooth

enum SidebarItem: Hashable {
    case all
    case group(UUID)
    case device(UUID)
}

struct GroupDraft: Identifiable {
    var group: LightGroup
    var isNew: Bool
    var id: UUID { group.id }
}

struct SceneDraft: Identifiable {
    var scene: LightScene
    var isNew: Bool
    /// The lights the editor previews on and captures "current look" from.
    var targets: [MelkDevice]
    var id: UUID { scene.id }
}

/// Window-level UI state: selection plus whichever sheet or alert is up.
@MainActor
@Observable
final class Router {
    var selection: SidebarItem? = .all
    var groupDraft: GroupDraft?
    var sceneDraft: SceneDraft?
    var renaming: MelkDevice?
    var renameText = ""
    var forgetting: MelkDevice?

    func rename(_ device: MelkDevice) {
        renameText = device.name
        renaming = device
    }

    func newGroup(with members: [UUID] = []) {
        groupDraft = GroupDraft(group: LightGroup(name: "", memberIDs: members), isNew: true)
    }

    func edit(_ group: LightGroup) {
        groupDraft = GroupDraft(group: group, isNew: false)
    }

    func newScene(_ scene: LightScene, targets: [MelkDevice]) {
        sceneDraft = SceneDraft(scene: scene, isNew: true, targets: targets)
    }

    func edit(_ scene: LightScene, targets: [MelkDevice]) {
        sceneDraft = SceneDraft(scene: scene, isNew: false, targets: targets)
    }
}

struct ContentView: View {
    @Environment(MelkController.self) private var controller
    @State private var router = Router()

    var body: some View {
        @Bindable var router = router
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 230, ideal: 260)
        } detail: {
            detail
                .safeAreaInset(edge: .top, spacing: 0) {
                    BluetoothBanner(state: controller.bluetoothState)
                }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    controller.isScanning ? controller.stopScan() : controller.startScan()
                } label: {
                    if controller.isScanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Scan for Lights", systemImage: "arrow.clockwise")
                    }
                }
                .help(controller.isScanning ? "Stop scanning" : "Scan for lights")
                .disabled(controller.bluetoothState != .poweredOn)
            }
        }
        .environment(router)
        .sheet(item: $router.groupDraft) { draft in
            GroupEditorView(draft: draft.group, isNew: draft.isNew) { saved in
                router.selection = .group(saved.id)
            }
            .environment(controller)
        }
        .sheet(item: $router.sceneDraft) { draft in
            SceneEditorView(draft: draft.scene, isNew: draft.isNew, targets: draft.targets)
                .environment(controller)
        }
        .alert("Rename Light", isPresented: Binding(
            get: { router.renaming != nil },
            set: { if !$0 { router.renaming = nil } }
        ), presenting: router.renaming) { device in
            TextField("Name", text: $router.renameText)
            Button("Rename") { controller.rename(device, to: router.renameText) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Forget this light?", isPresented: Binding(
            get: { router.forgetting != nil },
            set: { if !$0 { router.forgetting = nil } }
        ), presenting: router.forgetting) { device in
            Button("Forget \(device.name)", role: .destructive) {
                if router.selection == .device(device.id) { router.selection = .all }
                controller.forget(device)
            }
        } message: { device in
            Text("\(device.name) is removed from MelkLED and its groups. It comes back if a scan finds it again.")
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch router.selection ?? .all {
        case .all:
            AllLightsDetailView()
        case .group(let id):
            if let group = controller.groups.first(where: { $0.id == id }) {
                GroupDetailView(group: group)
            } else {
                ContentUnavailableView("No Group Selected", systemImage: "square.grid.2x2")
            }
        case .device(let id):
            if let device = controller.device(id) {
                DeviceDetailView(device: device)
            } else {
                ContentUnavailableView("No Light Selected", systemImage: "lightbulb")
            }
        }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @Environment(MelkController.self) private var controller
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        List(selection: $router.selection) {
            Section {
                SidebarRow(title: "All Lights", detail: allDetail, symbol: "lightbulb.2.fill",
                           tint: .accentColor, targets: controller.devices)
                    .tag(SidebarItem.all)
            }

            Section("Groups") {
                ForEach(controller.groups) { group in
                    let members = controller.members(of: group)
                    SidebarRow(title: group.name, detail: groupDetail(members), symbol: "square.grid.2x2.fill",
                               tint: .secondary, targets: members)
                        .tag(SidebarItem.group(group.id))
                        .contextMenu {
                            Button("Edit Group…") { router.edit(group) }
                            Button("Delete Group", role: .destructive) {
                                if router.selection == .group(group.id) { router.selection = .all }
                                controller.deleteGroup(group)
                            }
                        }
                }
                .onMove { controller.moveGroups(from: $0, to: $1) }

                Button {
                    router.newGroup()
                } label: {
                    Label("New Group…", systemImage: "plus.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(controller.devices.isEmpty)
            }

            Section("Lights") {
                ForEach(controller.devices) { device in
                    DeviceRow(device: device)
                        .tag(SidebarItem.device(device.id))
                        .contextMenu { DeviceMenuItems(device: device) }
                }
                .onMove { controller.moveDevices(from: $0, to: $1) }

                if controller.devices.isEmpty {
                    Text(controller.isScanning ? "Looking for lights…" : "No lights found yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    private var allDetail: String {
        let on = controller.devices.filter(\.state.isOn).count
        let n = controller.devices.count
        return n == 0 ? "No lights" : on == 0 ? "\(n) light\(n == 1 ? "" : "s"), all off" : "\(on) of \(n) on"
    }

    private func groupDetail(_ members: [MelkDevice]) -> String {
        members.isEmpty ? "No lights" : members.map(\.name).joined(separator: ", ")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(controller.bluetoothState == .poweredOn ? Color.green : Color.secondary)
                .frame(width: 7, height: 7)
            Text(controller.notice ?? "\(controller.readyCount) of \(controller.devices.count) connected")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
    }
}

/// Sidebar row for All Lights or a group: icon, name, members, power switch.
private struct SidebarRow: View {
    @Environment(MelkController.self) private var controller
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let targets: [MelkDevice]

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            PowerSwitch(isOn: targets.contains { $0.state.isOn }) {
                controller.setPower($0, targets)
            }
            .disabled(targets.isEmpty)
        }
        .padding(.vertical, 2)
    }
}

private struct DeviceRow: View {
    @Environment(MelkController.self) private var controller
    let device: MelkDevice

    var body: some View {
        HStack(spacing: 10) {
            LightDot(state: device.state, size: 14)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                Text(device.isReady ? device.state.summary : device.connection.label)
                    .font(.caption)
                    .foregroundStyle(device.isReady || device.connection == .idle
                                     ? AnyShapeStyle(.secondary) : AnyShapeStyle(device.connection.color))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            PowerSwitch(isOn: device.state.isOn) { controller.setPower($0, [device]) }
        }
        .padding(.vertical, 2)
    }
}

/// Actions shared by a light's context menu and its detail page menu.
struct DeviceMenuItems: View {
    @Environment(MelkController.self) private var controller
    @Environment(Router.self) private var router
    let device: MelkDevice

    var body: some View {
        Button("Identify") { controller.identify(device) }
        Button("Rename…") { router.rename(device) }
        Divider()
        if device.connection == .idle {
            Button("Connect") { controller.connect(device) }
        } else {
            Button("Disconnect") { controller.disconnect(device) }
        }
        Divider()
        Button("Forget…", role: .destructive) { router.forgetting = device }
    }
}

// MARK: - Small shared views

struct PowerSwitch: View {
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Toggle("Power", isOn: Binding(get: { isOn }, set: onChange))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
    }
}

/// A dot showing what a light displays: its colour when on, hollow when off.
struct LightDot: View {
    let state: LightState
    var size: CGFloat = 12

    var body: some View {
        Circle()
            .fill(state.isOn ? AnyShapeStyle(state.displayColor) : AnyShapeStyle(.quaternary))
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(.black.opacity(0.15)))
            .shadow(color: state.isOn ? state.displayColor.opacity(0.7) : .clear, radius: 3)
    }
}

struct BluetoothBanner: View {
    let state: CBManagerState

    var body: some View {
        switch state {
        case .poweredOff:
            banner("Bluetooth is off", "Turn Bluetooth on to control your lights.",
                   action: "Open Bluetooth Settings", url: "x-apple.systempreferences:com.apple.BluetoothSettings")
        case .unauthorized:
            banner("MelkLED can't use Bluetooth",
                   "Allow it in System Settings > Privacy & Security > Bluetooth.",
                   action: "Open Privacy Settings",
                   url: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")
        case .unsupported:
            banner("Bluetooth LE isn't supported on this Mac", "MelkLED needs Bluetooth Low Energy.",
                   action: nil, url: nil)
        default:
            EmptyView()
        }
    }

    private func banner(_ title: String, _ message: String, action: String?, url: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if let action, let url, let link = URL(string: url) {
                Button(action) { NSWorkspace.shared.open(link) }
            }
        }
        .padding(12)
        .background(.orange.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
    }
}
