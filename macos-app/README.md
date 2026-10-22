# MelkLED.app: native macOS controller

A standalone SwiftUI + CoreBluetooth app for controlling **MELK-OA10** (and
other ELK-BLEDOM family) BLE LED strips locally. This is the production front
end for the project; the Python package (`../melk_led`) remains as a reference
protocol implementation and CLI.

## Why native

The MELK wire protocol is tiny and fully documented in
[../AGENTS.md](../AGENTS.md), so reimplementing it in Swift buys a first-class
native app with **zero py2app / TCC friction**: the app declares
`NSBluetoothAlwaysUsageDescription` in its own `Info.plist`, so it owns its
Bluetooth permission identity independent of any launching terminal.

## Features

- **Sidebar** with All Lights, your Groups and every light, each with an
  inline power switch and a live colour dot. Drag to reorder.
- **One control panel for any target** (a light, a group, or all lights):
  power, brightness, and a Colour / White / Effect mode switch.
  - Colour: hue/saturation wheel plus presets. Colours are always sent at
    full intensity; the brightness slider does the dimming.
  - White: temperature slider plus Cool / Daylight / Neutral / Soft / Warm.
  - Effect: the nine built-in effects plus speed.
- **Maximum brightness white**: White mode lights the strips' dedicated
  white LEDs and lays RGB on top (neutral = full RGB white), which is far
  brighter than RGB white alone. Warm and cool tint it. Switching from White
  to a colour or effect blinks the strip off for an instant, the only way to
  turn the white LEDs off. Brightness is also re-synced on every connect.
- **Scenes**: one tap to a look. Save the current look as a scene, or build a
  colour sequence that fades or jumps between colours (optionally looping).
  A starter set (Bright, Reading, Movie, Night, Party, Sunset, Ocean) is
  created on first launch; everything is editable, duplicable and deletable.
- **Menu bar extra**: all-lights power and brightness, a switch per group and
  light, and scenes, without opening the window. Closing the window keeps
  the app in the menu bar.
- **Sleep timer**: turn a light, group or everything off in 15 min to 2 h,
  dimming over the last 30 seconds.
- **Identify**: blink a light to find out which strip it is.
- **Reliable connections**: known lights connect at launch and reconnect with
  backoff after drop outs. Commands are queued per light with "latest value
  wins" coalescing and paced writes, so slider drags and fades never flood
  the radio. The mandatory MELK login handshake is handled automatically.
- **Lights menu** shortcuts: All On (⌥⌘↑), All Off (⌥⌘↓), Scan (⌘R).
- **Settings**: menu bar icon, open at login, connect at launch, maximum brightness white.

Everything persists as small JSON files in
`~/Library/Application Support/MelkLED/`: `devices.json` (names, order and
last known state per light), `groups.json`, `scenes.json`. Files from 1.x
(alias map, step-list scenes) are migrated on load.

## Build & run

Open `MelkLED.xcodeproj` in Xcode 16+ (developed against Xcode 26.5) and run,
or from the command line:

```bash
xcodebuild -project MelkLED.xcodeproj -scheme MelkLED -configuration Release build
open ~/Library/Developer/Xcode/DerivedData/MelkLED-*/Build/Products/Release/MelkLED.app
```

On first launch, macOS shows a one-time Bluetooth permission prompt. Click
Allow. The app targets macOS 14+.

A strip accepts one BLE connection at a time. If you also drive it from the
CLI or the official app, turn off "Connect to lights at launch" or quit
MelkLED first.

## Releases

Prebuilt `MelkLED.app` bundles are attached to
[GitHub Releases](https://github.com/ChrisJohnson89/melk-led/releases). To cut
a new one, bump the version by pushing a tag; the
[`release`](../.github/workflows/release.yml) workflow builds the app at that
version, zips it, and publishes the release automatically:

```bash
git tag v2.0.0
git push origin v2.0.0
```

CI has no Apple Developer certificate, so the published app is **unsigned**.
After downloading, clear the quarantine flag before first launch:

```bash
xattr -dr com.apple.quarantine /Applications/MelkLED.app
```

## Project layout

```
MelkLED/
  MelkLEDApp.swift                    app entry: window, menu bar extra, Settings, Lights menu
  ContentView.swift                   split view, sidebar rows, Router (sheets/alerts), Bluetooth banner
  Protocol/MelkProtocol.swift         pure wire protocol (port of protocol.py)
  Models/LightState.swift             RGB, LightState, LightCommand, coalescing Outbox
  Models/Scenes.swift                 LightScene (look / colour sequence), starter scenes, 1.x migration
  Models/Groups.swift                 group model
  Models/Persistence.swift            JSON stores (devices / groups / scenes)
  BLE/MelkDevice.swift                observable per-light model + transport state
  BLE/MelkController.swift            CoreBluetooth owner: scan, connect, login, reconnect, paced writes
  BLE/MelkController+Commands.swift   target commands, identify, sleep timer
  BLE/MelkController+Playback.swift   scene playback (instant looks, timed colour sequences)
  Views/ControlPanel.swift            the control panel for any set of lights
  Views/Controls.swift                colour wheel, gradient slider, cards, swatches
  Views/SceneViews.swift              scene grid, tile, scene editor
  Views/GroupEditorView.swift         group editor sheet
  Views/DetailViews.swift             light / group / all-lights adapters
  Views/MenuBarPanel.swift            menu bar extra
  Views/SettingsView.swift            Settings window
Tools/render-icon.swift               draws the app icon; regenerates AppIcon.appiconset (see header)
```
