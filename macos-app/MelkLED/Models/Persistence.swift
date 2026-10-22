//
//  Persistence.swift
//  MelkLED
//
//  Small JSON files in ~/Library/Application Support/MelkLED/:
//    devices.json  known lights: id, name, last known state (in sidebar order)
//    groups.json   user-defined groups
//    scenes.json   scenes (starter set written on first launch)
//

import Foundation

enum Storage {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("MelkLED", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func exists(_ filename: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(filename).path)
    }

    static func load<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = directory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, to filename: String) {
        let url = directory.appendingPathComponent(filename)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// A light as persisted between launches.
struct StoredDevice: Codable {
    var id: UUID
    var name: String
    var state: LightState
}

enum DeviceStore {
    static func load() -> [StoredDevice] {
        if let devices = Storage.load([StoredDevice].self, from: "devices.json") {
            return devices
        }
        // 1.x format: a bare alias map of peripheral UUID -> name.
        let aliases = Storage.load([String: String].self, from: "devices.json") ?? [:]
        return aliases.compactMap { key, name in
            UUID(uuidString: key).map { StoredDevice(id: $0, name: name, state: LightState()) }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func save(_ devices: [StoredDevice]) {
        Storage.save(devices, to: "devices.json")
    }
}

enum GroupStore {
    static func load() -> [LightGroup] {
        Storage.load([LightGroup].self, from: "groups.json") ?? []
    }

    static func save(_ groups: [LightGroup]) {
        Storage.save(groups, to: "groups.json")
    }
}

enum SceneStore {
    /// Saved scenes, or the starter set on first launch.
    static func load() -> [LightScene] {
        guard Storage.exists("scenes.json") else { return StarterScenes.all }
        return Storage.load([LightScene].self, from: "scenes.json") ?? []
    }

    static func save(_ scenes: [LightScene]) {
        Storage.save(scenes, to: "scenes.json")
    }
}
