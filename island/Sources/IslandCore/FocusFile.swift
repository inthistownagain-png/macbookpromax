import Foundation

public enum FocusFile {
    /// macOS keeps the active Focus in ~/Library/DoNotDisturb/DB/Assertions.json. The format is
    /// undocumented, so anything unexpected gives nil. A Focus on a schedule may not be listed.
    public static func isOn(_ json: Data) -> Bool? {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let data = root["data"] as? [[String: Any]] else { return nil }
        return data.contains { !($0["storeAssertionRecords"] as? [Any] ?? []).isEmpty }
    }
}
