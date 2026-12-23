import ServiceManagement
import SwiftUI
import IslandCore

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("General") {
                Picker("Open the island", selection: $settings.values.openOnHover) {
                    Text("On hover").tag(true)
                    Text("On click").tag(false)
                }
                Toggle("Open at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { opensAtLogin = SMAppService.mainApp.status == .enabled }
                    }
                Toggle("Look up lyrics on lrclib.net", isOn: $settings.values.fetchLyrics)
                Toggle("Keep clipboard history", isOn: $settings.values.clipboardHistory)
                Toggle("Watch the Downloads folder", isOn: $settings.values.watchDownloads)
            }
            Section("Tabs") {
                ForEach(IslandTab.allCases.filter { $0 != .home }) { tab in toggle(tab.title, \.tabs, tab) }
            }
            Section("Live activities") {
                ForEach(ActivityKind.allCases) { kind in toggle(kind.title, \.activities, kind) }
            }
            Section {
                ForEach(SignKind.allCases) { kind in toggle(kind.title, \.signs, kind) }
            } header: {
                Text("Signs")
            } footer: {
                Text("The Focus sign needs Full Disk Access.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 560)
    }

    private func toggle<T: Hashable>(_ title: String, _ path: WritableKeyPath<Preferences, Set<T>>, _ item: T) -> some View {
        Toggle(title, isOn: Binding(
            get: { settings.values[keyPath: path].contains(item) },
            set: { on in
                if on { settings.values[keyPath: path].insert(item) } else { settings.values[keyPath: path].remove(item) }
            }))
    }
}
