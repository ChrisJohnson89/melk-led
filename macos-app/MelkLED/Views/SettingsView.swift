//
//  SettingsView.swift
//  MelkLED
//
//  Settings window (Cmd-,). Preferences live in UserDefaults; the controller
//  reads them where it needs them.
//

import SwiftUI
import ServiceManagement

enum SettingsKey {
    static let autoConnect = "autoConnect"
    static let whiteLEDs = "useWhiteLEDs"
    static let showMenuBarExtra = "showMenuBarExtra"
}

struct SettingsView: View {
    @Environment(MelkController.self) private var controller
    @AppStorage(SettingsKey.autoConnect) private var autoConnect = true
    @AppStorage(SettingsKey.whiteLEDs) private var useWhiteLEDs = true
    @AppStorage(SettingsKey.showMenuBarExtra) private var showMenuBarExtra = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Show in menu bar", isOn: $showMenuBarExtra)
                Toggle("Open at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: setLaunchAtLogin
                ))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            } footer: {
                Text("With the menu bar icon on, closing the window keeps MelkLED running there.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Connect to lights at launch", isOn: $autoConnect)
            } footer: {
                Text("Keeps lights connected so the first tap is instant. A strip accepts one connection at a time, so turn this off if you also drive it from the CLI or the official app.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Maximum brightness white", isOn: $useWhiteLEDs)
                    .onChange(of: useWhiteLEDs) { controller.refreshWhite() }
            } footer: {
                Text("White mode lights the strips' dedicated white LEDs with RGB on top, about as bright as they go. Switching from White to a colour or effect blinks the strip off for an instant, the only way to turn the white LEDs off. Turn this off to use the strip's standard white-temperature command instead.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
