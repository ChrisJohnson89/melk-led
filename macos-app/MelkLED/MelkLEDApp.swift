//
//  MelkLEDApp.swift
//  MelkLED
//
//  A standalone macOS app for controlling MELK-OA10 BLE LED strips locally:
//  no cloud, no official app. Declares its own Bluetooth usage string in
//  Info.plist, so it owns its TCC identity.
//
//  Scenes: the main window, a menu bar extra, and Settings.
//

import SwiftUI

@main
struct MelkLEDApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = MelkController()
    @AppStorage(SettingsKey.showMenuBarExtra) private var showMenuBarExtra = true

    var body: some SwiftUI.Scene {
        Window("MelkLED", id: "main") {
            ContentView()
                .environment(controller)
                .frame(minWidth: 780, minHeight: 600)
        }
        .defaultSize(width: 1000, height: 760)
        .commands { LightsCommands(controller: controller) }

        MenuBarExtra("MelkLED", systemImage: "lightbulb.led.fill", isInserted: $showMenuBarExtra) {
            MenuBarPanel()
                .environment(controller)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(controller)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Keep running in the menu bar after the window closes, unless the menu
    /// bar icon is turned off.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(UserDefaults.standard.object(forKey: SettingsKey.showMenuBarExtra) as? Bool ?? true)
    }
}

struct LightsCommands: Commands {
    let controller: MelkController

    var body: some Commands {
        CommandMenu("Lights") {
            Button("Turn All On") { controller.setPower(true, controller.devices) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Turn All Off") { controller.setPower(false, controller.devices) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Divider()
            Button("Stop Colour Sequence") { controller.stopPlayback() }
                .disabled(controller.playing == nil)
            Button("Cancel Sleep Timer") { controller.cancelSleepTimer() }
                .disabled(controller.sleepTimer == nil)
            Divider()
            Button("Scan for Lights") { controller.startScan() }
                .keyboardShortcut("r")
        }
    }
}
