import Foundation

public enum Simulators {
    struct Devices: Decodable {
        struct Device: Decodable {
            var name, udid, state, dataPath: String
            var dataPathSize: Int64?
            var lastUsedAt: String?
            var isAvailable: Bool?
        }
        var devices: [String: [Device]]
    }
    struct Runtime: Decodable {
        var identifier, version: String
        var platformIdentifier: String?
        var sizeBytes: Int64?
        var deletable: Bool?
        var lastUsedAt: String?
    }

    static func date(_ text: String?) -> Date? { text.flatMap { try? Date($0, strategy: .iso8601) } }

    public static func items() -> [Item] {
        var items: [Item] = []
        if let data = try? Shell.run("xcrun", ["simctl", "list", "devices", "-j"]),
           let list = try? JSONDecoder().decode(Devices.self, from: data) {
            for (runtime, devices) in list.devices {
                // "com.apple.CoreSimulator.SimRuntime.iOS-27-0" reads as "iOS 27.0"
                let parts = (runtime.split(separator: ".").last ?? "").split(separator: "-")
                let system = parts.isEmpty ? "" : "\(parts[0]) \(parts.dropFirst().joined(separator: "."))"
                for device in devices where device.state == "Shutdown" && (device.dataPathSize ?? 0) > 50_000_000 {
                    let orphan = device.isAvailable == false
                    items.append(Item(group: .xcode, name: "\(device.name) simulator, \(system)",
                                      detail: orphan ? "Its iOS version is gone, so it can’t run. Deletes the apps and data on it"
                                          : "Deletes the simulator with its apps and data",
                                      size: device.dataPathSize ?? 0, rebuilds: false,
                                      action: .command("xcrun", ["simctl", "delete", device.udid]),
                                      path: (device.dataPath as NSString).deletingLastPathComponent, date: date(device.lastUsedAt), kind: "Simulators"))
                }
            }
        }
        if let data = try? Shell.run("xcrun", ["simctl", "runtime", "list", "-j"]),
           let list = try? JSONDecoder().decode([String: Runtime].self, from: data) {
            let names = ["iphonesimulator": "iOS", "watchsimulator": "watchOS", "appletvsimulator": "tvOS", "xrsimulator": "visionOS"]
            for runtime in list.values where runtime.deletable == true {
                let platform = runtime.platformIdentifier?.split(separator: ".").last.flatMap { names[String($0)] } ?? "Simulator"
                items.append(Item(group: .xcode, name: "\(platform) \(runtime.version) simulator runtime",
                                  detail: "Its simulators stop working until you download it again in Xcode",
                                  size: runtime.sizeBytes ?? 0, rebuilds: false,
                                  action: .command("xcrun", ["simctl", "runtime", "delete", runtime.identifier]), date: date(runtime.lastUsedAt), kind: "Runtimes"))
            }
        }
        return items
    }
}
