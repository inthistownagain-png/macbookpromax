import AppKit
import SwiftUI
import DockCore

/// The saved state: settings, pinned items and widgets. Changes are written shortly after they happen.
@MainActor final class Store: ObservableObject {
    @Published var state: DockState { didSet { if state != oldValue { scheduleSave(); changed() } } }
    var changed: () -> Void = {}
    private let file = AppInfo.supportFolder.appendingPathComponent("state.json")
    private var pending: Ticker?

    init() {
        if let data = try? Data(contentsOf: file) {
            if let s = try? JSONDecoder().decode(DockState.self, from: data) { state = s }
            else {
                // Keep the unreadable file rather than overwriting it with defaults.
                let aside = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: file, to: aside)
                state = DockState()
            }
        } else { state = DockState() }
        if !state.importedSystemDock {
            state.pinned = SystemDock.pinnedItems()
            state.importedSystemDock = true
            save()
        }
    }

    private func scheduleSave() {
        pending?.stop()
        pending = Ticker(0.5, repeats: false) { [weak self] in self?.save() }
    }
    func save() {
        pending?.stop(); pending = nil
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: file, options: .atomic) }
    }

    func widget(_ id: UUID) -> WidgetInstance? { state.widgets.first { $0.id == id } }
    func update(_ id: UUID, _ change: (inout WidgetData) -> Void) {
        guard let i = state.widgets.firstIndex(where: { $0.id == id }) else { return }
        change(&state.widgets[i].data)
    }
    func data(_ id: UUID) -> Binding<WidgetData> {
        Binding(get: { self.widget(id)?.data ?? WidgetData() }, set: { new in self.update(id) { $0 = new } })
    }
    func isPlaced(_ kind: WidgetKind) -> Bool { state.widgets.contains { $0.kind == kind } }
}
