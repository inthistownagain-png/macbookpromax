import Foundation

/// Everything the app saves.
public struct PadLibrary: Codable, Equatable, Sendable {
    public var holdKey: HoldKey
    public var holdDelay: Double
    public var showOverlay: Bool
    public var haptics: Bool
    /// Always holds at least one layout after `repaired()`.
    public var layouts: [PadLayout]
    public var defaultLayoutID: UUID
    /// Bundle identifier to layout.
    public var appLayouts: [String: UUID]

    public init(layouts: [PadLayout] = [Templates.everyday.makeLayout()]) {
        let layouts = layouts.isEmpty ? [Templates.everyday.makeLayout()] : layouts
        holdKey = .rightCommand
        holdDelay = 0.15
        showOverlay = true
        haptics = true
        self.layouts = layouts
        defaultLayoutID = layouts[0].id
        appLayouts = [:]
    }

    public func layout(forApp bundleID: String?) -> PadLayout {
        let id = bundleID.flatMap { appLayouts[$0] } ?? defaultLayoutID
        return layouts.first { $0.id == id }
            ?? layouts.first { $0.id == defaultLayoutID }
            ?? layouts.first
            ?? Templates.everyday.makeLayout()
    }

    public mutating func removeLayout(_ id: UUID) {
        guard layouts.count > 1 else { return }
        layouts.removeAll { $0.id == id }
        self = repaired()
    }

    /// Fixes dangling references and out-of-range values from a hand-edited file.
    public func repaired() -> PadLibrary {
        var copy = self
        if copy.layouts.isEmpty { copy.layouts = [Templates.everyday.makeLayout()] }
        copy.layouts = copy.layouts.map { $0.repaired() }
        let ids = Set(copy.layouts.map(\.id))
        if !ids.contains(copy.defaultLayoutID) { copy.defaultLayoutID = copy.layouts[0].id }
        copy.appLayouts = copy.appLayouts.filter { ids.contains($0.value) }
        copy.holdDelay = copy.holdDelay.isFinite ? min(max(copy.holdDelay, 0), 1) : 0.15
        return copy
    }
}

extension PadLayout {
    func repaired() -> PadLayout {
        var copy = self
        copy.buttons = Array(copy.buttons.prefix(Self.maxButtons))
        for edge in PadEdge.allCases {
            guard var slider = copy[edge] else { continue }
            slider.sensitivity = slider.sensitivity.isFinite ? min(max(slider.sensitivity, 0.25), 4) : 1
            copy[edge] = slider
        }
        copy.gestures = copy.gestures.filter { gesture in
            gesture.samples.contains { ShapeRecognizer.normalize($0) != nil }
        }
        return copy
    }
}

public enum LayoutFile {
    public static let fileExtension = "padlayout"
    static let currentVersion = 1
    static let maximumSize = 5_000_000

    public enum ImportError: Error, Equatable, LocalizedError {
        case tooLarge, notALayout, newerVersion

        public var errorDescription: String? {
            switch self {
            case .tooLarge: return "This file is too large to be a layout."
            case .notALayout: return "This file isn’t a layout, or it is damaged."
            case .newerVersion: return "This layout was made with a newer version of the app."
            }
        }
    }

    private struct Header: Codable { var format: String; var version: Int }
    private struct Body: Codable { var format: String; var version: Int; var layout: PadLayout }

    public static func export(_ layout: PadLayout) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Body(format: fileExtension, version: currentVersion, layout: layout))
    }

    /// The imported layout gets new ids, so it never replaces one the person already has.
    public static func read(_ data: Data) throws -> PadLayout {
        guard data.count <= maximumSize else { throw ImportError.tooLarge }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == fileExtension else {
            throw ImportError.notALayout
        }
        guard header.version <= currentVersion else { throw ImportError.newerVersion }
        guard var layout = try? decoder.decode(Body.self, from: data).layout else { throw ImportError.notALayout }
        layout.id = UUID()
        for i in layout.buttons.indices { layout.buttons[i].id = UUID() }
        for i in layout.gestures.indices { layout.gestures[i].id = UUID() }
        return layout.repaired()
    }
}

public struct LibraryStore {
    public let url: URL
    public init(url: URL) { self.url = url }

    /// A file that can't be read is set aside, never overwritten.
    public func load() -> PadLibrary {
        guard let data = try? Data(contentsOf: url) else { return PadLibrary() }
        if let library = try? JSONDecoder().decode(PadLibrary.self, from: data) { return library.repaired() }
        let stamp = Int(Date().timeIntervalSince1970)
        let backup = url.deletingPathExtension().appendingPathExtension("damaged-\(stamp).json")
        try? FileManager.default.moveItem(at: url, to: backup)
        return PadLibrary()
    }

    public func save(_ library: PadLibrary) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(library).write(to: url, options: .atomic)
    }
}
