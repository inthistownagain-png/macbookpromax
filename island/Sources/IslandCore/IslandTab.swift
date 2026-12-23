import Foundation

/// The seventeen pages of the open island, in their default order.
public enum IslandTab: String, CaseIterable, Codable, Identifiable, Sendable {
    case home, nowPlaying, lyrics, timer, battery, upNext, shelf, clipboard, notes
    case terminal, aiUsage, colorPicker, keepAwake, mirror, downloads, devices, stats

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .nowPlaying: return "Now Playing"
        case .lyrics: return "Lyrics"
        case .timer: return "Timer"
        case .battery: return "Battery"
        case .upNext: return "Up Next"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        case .notes: return "Notes"
        case .terminal: return "Terminal"
        case .aiUsage: return "AI Usage"
        case .colorPicker: return "Color Picker"
        case .keepAwake: return "Keep Awake"
        case .mirror: return "Mirror"
        case .downloads: return "Downloads"
        case .devices: return "Devices"
        case .stats: return "Stats"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .nowPlaying: return "music.note"
        case .lyrics: return "quote.bubble.fill"
        case .timer: return "timer"
        case .battery: return "battery.75percent"
        case .upNext: return "calendar"
        case .shelf: return "tray.fill"
        case .clipboard: return "doc.on.clipboard"
        case .notes: return "note.text"
        case .terminal: return "terminal.fill"
        case .aiUsage: return "sparkles"
        case .colorPicker: return "eyedropper"
        case .keepAwake: return "cup.and.saucer.fill"
        case .mirror: return "person.crop.square"
        case .downloads: return "arrow.down.circle.fill"
        case .devices: return "headphones"
        case .stats: return "chart.bar.fill"
        }
    }

    /// Only these pages may ever take the keyboard, and only once clicked.
    public var acceptsKeyboard: Bool {
        self == .notes || self == .clipboard || self == .terminal
    }
}
