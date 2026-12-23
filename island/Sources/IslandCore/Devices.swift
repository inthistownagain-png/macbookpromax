import Foundation

public struct BluetoothDevice: Equatable, Identifiable, Sendable {
    public var name: String
    public var kind: String
    /// Percentages by part: "Left", "Right", "Case" or "Battery".
    public var batteries: [String: Int]
    public var id: String { name }
    public var isHeadphones: Bool { ["headphones", "headset"].contains(kind.lowercased()) || name.contains("AirPods") }
    public var lowest: Int? { batteries.filter { $0.key != "Case" }.values.min() }
    public var symbol: String {
        if isHeadphones { return name.contains("Max") ? "airpodsmax" : name.contains("AirPods") ? "airpods" : "headphones" }
        switch kind.lowercased() {
        case "keyboard": return "keyboard"
        case "mouse": return "magicmouse.fill"
        case "trackpad": return "rectangle.and.hand.point.up.left.fill"
        default: return "wave.3.right"
        }
    }
}

public enum BluetoothReport {
    /// Reads connected devices from `system_profiler SPBluetoothDataType -json`.
    public static func connected(_ json: Data) -> [BluetoothDevice] {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        let labels = ["device_batteryLevelMain": "Battery", "device_batteryLevelLeft": "Left",
                      "device_batteryLevelRight": "Right", "device_batteryLevelCase": "Case"]
        return sections
            .flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
            .flatMap { entry in entry.compactMap { name, value -> BluetoothDevice? in
                guard let info = value as? [String: Any] else { return nil }
                var batteries: [String: Int] = [:]
                for (key, label) in labels {
                    if let text = info[key] as? String, let n = Int(text.filter(\.isNumber)) { batteries[label] = n }
                }
                return BluetoothDevice(name: name, kind: info["device_minorType"] as? String ?? "", batteries: batteries)
            } }
            .sorted { $0.name < $1.name }
    }
}
