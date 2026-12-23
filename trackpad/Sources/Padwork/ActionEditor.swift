import AppKit
import PadCore
import SwiftUI
import UniformTypeIdentifiers

/// Records the next key press as a shortcut.
struct KeyRecorder: View {
    @Binding var stroke: KeyStroke
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? stroke.symbols : "Press keys…") { monitor == nil ? start() : stop() }
            .frame(minWidth: 90)
            .onDisappear(perform: stop)
            .accessibilityLabel("Shortcut \(stroke.symbols). Click to change.")
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let key = KeyboardMap.current().name(for: event.keyCode) {
                var modifiers: KeyModifiers = []
                if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
                if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
                if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
                if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
                stroke = KeyStroke(key: key, modifiers: modifiers)
            }
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

struct ActionEditor: View {
    @Binding var action: PadAction

    private enum Kind: String, CaseIterable {
        case none = "Nothing", keys = "Press keys", system = "Mac control", openApp = "Open app"
        case openURL = "Open link", shortcut = "Run Shortcut", text = "Type text"
    }

    private var kind: Binding<Kind> {
        Binding {
            switch action {
            case .none: return .none
            case .keys: return .keys
            case .system: return .system
            case .openApp: return .openApp
            case .openURL: return .openURL
            case .shortcut: return .shortcut
            case .text: return .text
            }
        } set: { new in
            switch new {
            case .none: action = .none
            case .keys: action = .keys(KeyStroke(key: "c", modifiers: .command))
            case .system: action = .system(.playPause)
            case .openApp: action = .openApp("com.apple.finder")
            case .openURL: action = .openURL("https://")
            case .shortcut: action = .shortcut("")
            case .text: action = .text("")
            }
        }
    }

    var body: some View {
        HStack {
            Picker("Action", selection: kind) {
                ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .frame(width: 130)
            detail
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch action {
        case .none:
            EmptyView()
        case .keys(let stroke):
            KeyRecorder(stroke: Binding { stroke } set: { action = .keys($0) })
        case .system(let system):
            Picker("Control", selection: Binding { system } set: { action = .system($0) }) {
                ForEach(SystemAction.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
        case .openApp(let id):
            Button(AppInfo.name(id)) {
                if let chosen = AppInfo.choose() { action = .openApp(chosen) }
            }
        case .openURL(let url):
            field("https://example.com", url) { .openURL($0) }
        case .shortcut(let name):
            field("Name in the Shortcuts app", name) { .shortcut($0) }
        case .text(let text):
            field("Text to type", text) { .text($0) }
        }
    }

    private func field(_ prompt: String, _ value: String, _ make: @escaping (String) -> PadAction) -> some View {
        TextField(prompt, text: Binding { value } set: { action = make($0) })
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
    }
}

@MainActor
enum AppInfo {
    static func name(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
    }

    static func icon(_ bundleID: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            NSWorkspace.shared.icon(forFile: $0.path)
        }
    }

    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}
