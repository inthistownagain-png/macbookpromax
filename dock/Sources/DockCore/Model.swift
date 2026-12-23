import Foundation

public enum DockPosition: String, Codable, CaseIterable, Sendable { case bottom, left, right
    public var isVertical: Bool { self != .bottom }
}
public enum MinimizeEffect: String, Codable, CaseIterable, Sendable { case genie, scale }
public enum OverflowMode: String, Codable, CaseIterable, Sendable { case pages, stack }
public enum LaunchAnimation: String, Codable, CaseIterable, Sendable { case bounce, none }

public struct DockSettings: Codable, Equatable, Sendable {
    public var iconSize = 52.0
    public var magnify = true
    public var magnifiedSize = 84.0
    public var position = DockPosition.bottom
    public var autoHide = false
    public var showIndicators = true
    public var showRecents = true
    public var showTrash = true
    public var showBadges = false
    public var launchAnimation = LaunchAnimation.bounce
    public var minimizeEffect = MinimizeEffect.genie
    public var overflow = OverflowMode.pages
    public init() {}

    /// A missing or unreadable key falls back to its default, so old settings files keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { (try? c.decode(T.self, forKey: k)) ?? fallback }
        let d = DockSettings()
        iconSize = min(max(get(.iconSize, d.iconSize), Self.iconRange.lowerBound), Self.iconRange.upperBound)
        magnify = get(.magnify, d.magnify)
        magnifiedSize = min(max(get(.magnifiedSize, d.magnifiedSize), Self.magnifiedRange.lowerBound), Self.magnifiedRange.upperBound)
        position = get(.position, d.position)
        autoHide = get(.autoHide, d.autoHide)
        showIndicators = get(.showIndicators, d.showIndicators)
        showRecents = get(.showRecents, d.showRecents)
        showTrash = get(.showTrash, d.showTrash)
        showBadges = get(.showBadges, d.showBadges)
        launchAnimation = get(.launchAnimation, d.launchAnimation)
        minimizeEffect = get(.minimizeEffect, d.minimizeEffect)
        overflow = get(.overflow, d.overflow)
    }
    public static let iconRange = 28.0...96.0
    public static let magnifiedRange = 32.0...144.0
    /// The largest size an icon reaches under the pointer.
    public var peakSize: Double { magnify ? max(iconSize, magnifiedSize) : iconSize }
}

public enum WidgetGroup: String, CaseIterable, Sendable {
    case time = "Time and calendar", focus = "Focus", media = "Media", mac = "Your Mac", developer = "Developer", tools = "Tools"
}

public enum WidgetKind: String, Codable, CaseIterable, Sendable {
    case clock, upNext, countdown, progress, moon
    case timer, stopwatch, pomodoro, todo, counter, breathe
    case nowPlaying, photoFrame
    case battery, sound, keepAwake, activity, network, storage, sleep, desktopIcons
    case devServers, git, github, containers, simulators, endpoints, timestamp, aiUsage
    case note, colorPicker, shortcuts, appearance, calculator, emoji, clipboard, dictionary
    case converter, qrCode, generator, textTools, shelf

    public var title: String {
        switch self {
        case .upNext: return "Up Next"
        case .todo: return "To-Do"
        case .nowPlaying: return "Now Playing"
        case .photoFrame: return "Photo Frame"
        case .keepAwake: return "Keep Awake"
        case .sleep: return "Sleep"
        case .desktopIcons: return "Desktop Icons"
        case .devServers: return "Dev Servers"
        case .github: return "GitHub"
        case .aiUsage: return "AI Usage"
        case .colorPicker: return "Color Picker"
        case .qrCode: return "QR Code"
        case .textTools: return "Text Tools"
        default: return rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }

    public var group: WidgetGroup {
        switch self {
        case .clock, .upNext, .countdown, .progress, .moon: return .time
        case .timer, .stopwatch, .pomodoro, .todo, .counter, .breathe: return .focus
        case .nowPlaying, .photoFrame: return .media
        case .battery, .sound, .keepAwake, .activity, .network, .storage, .sleep, .desktopIcons: return .mac
        case .devServers, .git, .github, .containers, .simulators, .endpoints, .timestamp, .aiUsage: return .developer
        default: return .tools
        }
    }

    /// Widgets with a value to show get a wider tile. The rest are a button with a symbol.
    public var isWide: Bool {
        switch self {
        case .breathe, .photoFrame, .sleep, .desktopIcons, .colorPicker, .shortcuts, .appearance, .calculator,
             .emoji, .dictionary, .converter, .qrCode, .generator, .textTools: return false
        default: return true
        }
    }

    /// SF Symbols name.
    public var symbol: String {
        switch self {
        case .clock: return "clock"
        case .upNext: return "calendar"
        case .countdown: return "hourglass"
        case .progress: return "chart.bar.fill"
        case .moon: return "moon.fill"
        case .timer: return "timer"
        case .stopwatch: return "stopwatch"
        case .pomodoro: return "leaf.fill"
        case .todo: return "checklist"
        case .counter: return "number"
        case .breathe: return "wind"
        case .nowPlaying: return "music.note"
        case .photoFrame: return "photo"
        case .battery: return "battery.75"
        case .sound: return "speaker.wave.2.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        case .activity: return "cpu"
        case .network: return "arrow.up.arrow.down"
        case .storage: return "internaldrive"
        case .sleep: return "powersleep"
        case .desktopIcons: return "menubar.dock.rectangle"
        case .devServers: return "server.rack"
        case .git: return "arrow.triangle.branch"
        case .github: return "tray.full"
        case .containers: return "shippingbox"
        case .simulators: return "iphone"
        case .endpoints: return "antenna.radiowaves.left.and.right"
        case .timestamp: return "calendar.badge.clock"
        case .aiUsage: return "sparkles"
        case .note: return "note.text"
        case .colorPicker: return "eyedropper"
        case .shortcuts: return "square.stack.3d.up"
        case .appearance: return "circle.lefthalf.filled"
        case .calculator: return "plus.forwardslash.minus"
        case .emoji: return "face.smiling"
        case .clipboard: return "doc.on.clipboard"
        case .dictionary: return "character.book.closed"
        case .converter: return "ruler"
        case .qrCode: return "qrcode"
        case .generator: return "key.fill"
        case .textTools: return "textformat"
        case .shelf: return "tray.and.arrow.down"
        }
    }
}

public struct TodoItem: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var done = false
    public init(text: String) { self.text = text }
}

/// Everything one placed widget remembers. A widget uses only the fields it needs.
public struct WidgetData: Codable, Equatable, Sendable {
    public var text: String?
    public var date: Date?
    public var count: Int?
    public var path: String?
    public var items: [String]?
    public var todos: [TodoItem]?
    public var clock: RunningClock?
    public var duration: Double?
    public init() {}
    public var isEmpty: Bool { self == WidgetData() }
}

public struct WidgetInstance: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var kind: WidgetKind
    public var data = WidgetData()
    public init(_ kind: WidgetKind) { self.kind = kind }
}

public struct PinnedItem: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case app, folder }
    public var kind: Kind
    public var path: String
    public var id: String { path }
    public init(_ kind: Kind, path: String) { self.kind = kind; self.path = path }
}

public struct DockState: Codable, Equatable, Sendable {
    public var settings = DockSettings()
    public var pinned: [PinnedItem] = []
    public var widgets: [WidgetInstance] = WidgetPreset.everyday.kinds.map { WidgetInstance($0) }
    public var recentApps: [String] = []
    public var importedSystemDock = false
    public init() {}

    public mutating func noteLaunched(_ path: String) {
        recentApps.removeAll { $0 == path }
        recentApps.insert(path, at: 0)
        if recentApps.count > 12 { recentApps.removeLast(recentApps.count - 12) }
    }
    /// Recent apps that aren't already in the Dock for another reason.
    public func visibleRecents(running: Set<String>, limit: Int = 3) -> [String] {
        guard settings.showRecents else { return [] }
        let shown = Set(pinned.map(\.path)).union(running)
        return Array(recentApps.filter { !shown.contains($0) }.prefix(limit))
    }
    /// Swaps the layout. Widgets the user has set up stay in place.
    public mutating func apply(_ preset: WidgetPreset) {
        var wanted = preset.kinds
        var result: [WidgetInstance] = []
        for w in widgets {
            if let i = wanted.firstIndex(of: w.kind) { result.append(w); wanted.remove(at: i) }
            else if !w.data.isEmpty { result.append(w) }
        }
        widgets = result + wanted.map { WidgetInstance($0) }
    }
}

public enum WidgetPreset: String, CaseIterable, Sendable {
    case everyday = "Everyday", developer = "Developer", productivity = "Productivity", student = "Student", system = "System Monitor"
    public var kinds: [WidgetKind] {
        switch self {
        case .everyday: return [.nowPlaying, .clock, .battery, .timer, .note]
        case .developer: return [.git, .devServers, .containers, .aiUsage, .timestamp]
        case .productivity: return [.upNext, .todo, .pomodoro, .note, .clipboard]
        case .student: return [.pomodoro, .todo, .countdown, .calculator, .dictionary]
        case .system: return [.activity, .network, .storage, .battery, .keepAwake]
        }
    }
}
