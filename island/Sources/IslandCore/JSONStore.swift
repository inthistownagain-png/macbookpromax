import Foundation

/// Small JSON files in one folder. A file that cannot be read is moved aside, not overwritten.
public struct JSONStore: Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    public func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        let url = file(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        let aside = url.appendingPathExtension("unreadable")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    public func save<T: Encodable>(_ value: T, _ name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: file(name), options: .atomic)
    }
    private func file(_ name: String) -> URL { folder.appendingPathComponent(name + ".json") }
}
