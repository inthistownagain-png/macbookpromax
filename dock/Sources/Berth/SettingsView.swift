import AppKit
import SwiftUI
import ServiceManagement
import DockCore

struct SettingsView: View {
    @ObservedObject var store: Store
    @State private var loginError = ""
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        TabView {
            dock.tabItem { Label("Dock", systemImage: "dock.rectangle") }
            widgets.tabItem { Label("Widgets", systemImage: "square.grid.2x2") }
            general.tabItem { Label("General", systemImage: "gearshape") }
            about.tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 520, height: 560)
    }

    private var s: Binding<DockSettings> { $store.state.settings }

    // Changes show in the real Dock as you make them.
    private var dock: some View {
        Form {
            Section("Size") {
                Slider(value: s.iconSize, in: DockSettings.iconRange) { Text("Icon size") }
                Toggle("Magnification", isOn: s.magnify)
                Slider(value: s.magnifiedSize, in: DockSettings.magnifiedRange) { Text("Size under the pointer") }.disabled(!store.state.settings.magnify)
            }
            Section("Behavior") {
                Picker("Position", selection: s.position) { ForEach(DockPosition.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                Toggle("Hide automatically", isOn: s.autoHide)
                Picker("Opening apps", selection: s.launchAnimation) { Text("Bounce").tag(LaunchAnimation.bounce); Text("No animation").tag(LaunchAnimation.none) }
                Picker("Minimize windows with", selection: s.minimizeEffect) { Text("Genie").tag(MinimizeEffect.genie); Text("Scale").tag(MinimizeEffect.scale) }
            }
            Section("Show") {
                Toggle("Dots under open apps", isOn: s.showIndicators)
                Toggle("Recent apps", isOn: s.showRecents)
                Toggle("Trash", isOn: s.showTrash)
                Toggle("Unread badges", isOn: s.showBadges).onChange(of: store.state.settings.showBadges) { _, on in if on, !Badges.allowed { Badges.ask() } }
                if store.state.settings.showBadges, !Badges.allowed { Text("Badges need the Accessibility permission in System Settings.").font(.caption).foregroundStyle(.secondary) }
            }
        }.formStyle(.grouped)
    }

    private var widgets: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Menu("Use a Layout") { ForEach(WidgetPreset.allCases, id: \.self) { p in Button(p.rawValue) { store.state.apply(p) } } }.fixedSize()
                Menu("Add Widget") {
                    ForEach(WidgetGroup.allCases, id: \.self) { g in
                        Menu(g.rawValue) { ForEach(WidgetKind.allCases.filter { $0.group == g }, id: \.self) { k in Button(k.title) { store.state.widgets.append(WidgetInstance(k)) } } }
                    }
                }.fixedSize()
                Spacer()
            }
            List {
                ForEach(store.state.widgets) { w in
                    HStack {
                        Label(w.kind.title, systemImage: w.kind.symbol)
                        Spacer()
                        Button { store.state.widgets.removeAll { $0.id == w.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain)
                    }
                }
                .onMove { store.state.widgets.move(fromOffsets: $0, toOffset: $1) }
            }
            Picker("Widgets that don't fit", selection: s.overflow) { Text("Show in pages").tag(OverflowMode.pages); Text("Go in a stack").tag(OverflowMode.stack) }
            Text("Switching layouts keeps any widget you have set up. Drag to change the order.").font(.caption).foregroundStyle(.secondary)
        }.padding(20)
    }

    private var general: some View {
        Form {
            Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginError = "" }
                catch { loginError = error.localizedDescription }
                atLogin = SMAppService.mainApp.status == .enabled
            }))
            if !loginError.isEmpty { Text(loginError).font(.caption).foregroundStyle(.red) }
            Button("Copy Apps from the macOS Dock Again") {
                for item in SystemDock.pinnedItems() where !store.state.pinned.contains(where: { $0.path == item.path }) { store.state.pinned.append(item) }
            }
            Button("Reset Dock Settings") { store.state.settings = DockSettings() }
        }.formStyle(.grouped)
    }

    private var about: some View {
        VStack(spacing: 10) {
            Image(systemName: "dock.rectangle").font(.system(size: 56))
            Text(AppInfo.name).font(.title)
            Text("Version \(AppInfo.version)").foregroundStyle(.secondary)
            Text("While \(AppInfo.name) is open it hides the macOS Dock. Quitting puts your Dock back the way it was.").multilineTextAlignment(.center)
            Text("No account and no tracking. Everything stays on this Mac.").foregroundStyle(.secondary)
        }.padding(40).frame(maxHeight: .infinity)
    }
}
