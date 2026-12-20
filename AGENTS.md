# MELK LED

The macOS app uses SwiftUI and CoreBluetooth. The Python package provides the CLI, API and offline protocol reference. See [protocol and platform notes](docs/protocol-and-platform.md) for device identity, handshake, command tables, project layout and Bluetooth permissions. Keep Swift and Python wire behavior aligned.

- Send the login handshake on each new connection. Only one client can use a strip at a time.
- Pass target arrays to `MelkController`. Manual changes stop the sequence on the affected lights. Keep coalescing in the outbox. Route stateful writes through `send` and raw transients through `transmit`.
- The strip is write-only. Persist last-sent state per light, restore brightness on first use and preserve the White-mode power cycle.
- Keep `protocol.py` free of BLE imports. Clamp human units there. Reuse the manager connection pool and keep retries in `MelkDevice._send`. Show friendly CLI and API errors.

Run `pytest` for offline tests. See [macOS build instructions](macos-app/README.md) for app work. Hardware self-tests visibly change lights.
