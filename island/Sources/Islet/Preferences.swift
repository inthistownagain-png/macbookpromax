import Combine
import Foundation
import IslandCore

struct Preferences: Codable, Equatable {
    var openOnHover = true
    var tabs = Set(IslandTab.allCases)
    var signs = Set(SignKind.allCases)
    var activities = Set(ActivityKind.allCases)
    /// Off until asked for, because macOS shows a permission prompt for the folder.
    var watchDownloads = false
    var fetchLyrics = true
    var clipboardHistory = true
}

@MainActor
final class Settings: ObservableObject {
    private static let key = "preferences"
    @Published var values: Preferences {
        didSet {
            guard values != oldValue, let data = try? JSONEncoder().encode(values) else { return }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
    init() {
        values = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
    }
    /// Home always stays, so the island is never empty.
    var visibleTabs: [IslandTab] { IslandTab.allCases.filter { $0 == .home || values.tabs.contains($0) } }
}
