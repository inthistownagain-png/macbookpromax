import AppKit
import PadCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if !model.isTrusted { PermissionBanner() }
            if let error = model.saveError {
                Label(error, systemImage: "exclamationmark.triangle").padding(8)
            }
            TabView {
                GeneralSettings(model: model).tabItem { Text("General") }
                LayoutSettings(model: model).tabItem { Text("Layouts") }
                AppSettings(model: model).tabItem { Text("Apps") }
            }
            .padding()
        }
        .frame(minWidth: 760, minHeight: 520)
        .sheet(isPresented: Binding { model.teaching != nil } set: { if !$0 { model.teaching = nil } }) {
            TeachingSheet(model: model)
        }
    }
}

private struct PermissionBanner: View {
    var body: some View {
        HStack {
            Label("Padwork needs permission to see the hold key and keep the pointer still.", systemImage: "hand.raised")
            Spacer()
            Button("Allow…") {
                let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
            }
        }
        .padding(12)
        .background(.orange.opacity(0.18))
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: AppModel
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Picker("Hold key", selection: $model.library.holdKey) {
                    ForEach(HoldKey.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                LabeledContent("Wait before opening") {
                    HStack {
                        Slider(value: $model.library.holdDelay, in: 0...0.6)
                        Text("\(model.library.holdDelay, format: .number.precision(.fractionLength(2))) s")
                            .monospacedDigit().frame(width: 56, alignment: .trailing)
                    }
                }
            } footer: {
                Text("Using the hold key in an ordinary shortcut never opens the pad.")
            }
            Section {
                Toggle("Show the map while the pad is open", isOn: $model.library.showOverlay)
                Toggle("Tap back when something happens", isOn: $model.library.haptics)
                Toggle("Open at login", isOn: Binding { opensAtLogin } set: { setLogin($0) })
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            Section { LabeledContent("Status", value: model.statusText) }
        }
        .formStyle(.grouped)
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct LayoutSettings: View {
    @ObservedObject var model: AppModel
    @State private var selection: UUID?
    @State private var importError: String?
    @State private var importReview: PadLayout?

    private var selected: UUID { selection ?? model.library.defaultLayoutID }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                List(selection: $selection) {
                    ForEach(model.library.layouts) { layout in
                        HStack {
                            Text(layout.name.isEmpty ? "Untitled" : layout.name)
                            Spacer()
                            if layout.id == model.library.defaultLayoutID {
                                Text("Default").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tag(layout.id)
                        .contextMenu {
                            Button("Use as default") { model.library.defaultLayoutID = layout.id }
                            Button("Delete", role: .destructive) { remove(layout.id) }
                                .disabled(model.library.layouts.count < 2)
                        }
                    }
                }
                HStack {
                    Menu("Add") {
                        Button("Empty layout") { add(PadLayout(name: "New layout")) }
                        ForEach(groups, id: \.self) { group in
                            Section(group) {
                                ForEach(Templates.all.filter { $0.group == group }) { template in
                                    Button(template.name) { add(template) }
                                }
                            }
                        }
                    }
                    Button("Import…", action: chooseImport)
                }
            }
            .frame(width: 220)
            Divider().padding(.horizontal, 12)
            if model.library.layouts.contains(where: { $0.id == selected }) {
                LayoutEditor(model: model, layout: binding(selected)).id(selected)
            }
        }
        .onAppear { if selection == nil { selection = model.library.defaultLayoutID } }
        .alert("Couldn’t import", isPresented: Binding { importError != nil } set: { if !$0 { importError = nil } }) {
            Button("OK") {}
        } message: { Text(importError ?? "") }
        .alert("Check this layout before adding it",
               isPresented: Binding { importReview != nil } set: { if !$0 { importReview = nil } },
               presenting: importReview) { layout in
            Button("Add layout") { add(layout) }
            Button("Cancel", role: .cancel) {}
        } message: { layout in
            Text("It can:\n" + layout.actionsToReview.map(describe).joined(separator: "\n"))
        }
    }

    private var groups: [String] {
        Templates.all.map(\.group).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func binding(_ id: UUID) -> Binding<PadLayout> {
        Binding {
            model.library.layouts.first { $0.id == id } ?? PadLayout(name: "")
        } set: { new in
            if let index = model.library.layouts.firstIndex(where: { $0.id == id }) { model.library.layouts[index] = new }
        }
    }

    private func add(_ layout: PadLayout) {
        model.library.layouts.append(layout)
        selection = layout.id
    }

    private func add(_ template: LayoutTemplate) {
        let layout = template.makeLayout()
        add(layout)
        if let app = template.bundleID, model.library.appLayouts[app] == nil { model.library.appLayouts[app] = layout.id }
    }

    private func remove(_ id: UUID) {
        model.library.removeLayout(id)
        if selection == id { selection = model.library.defaultLayoutID }
    }

    private func chooseImport() {
        let panel = NSOpenPanel()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let layout = try LayoutFile.read(Data(contentsOf: url))
            if layout.actionsToReview.isEmpty { add(layout) } else { importReview = layout }
        } catch {
            importError = error.localizedDescription
        }
    }

    private func describe(_ action: PadAction) -> String {
        switch action {
        case .openApp(let id): return "Open \(AppInfo.name(id))"
        case .openURL(let url): return "Open \(url)"
        case .shortcut(let name): return "Run the Shortcut “\(name)”"
        case .text(let text): return "Type “\(text)”"
        case .none, .keys, .system: return ""
        }
    }
}

private struct LayoutEditor: View {
    @ObservedObject var model: AppModel
    @Binding var layout: PadLayout
    @State private var exportError: String?

    var body: some View {
        Form {
            Section { TextField("Name", text: $layout.name) }
            Section("Edges") {
                SliderEditor(title: "Left", slider: $layout.left)
                SliderEditor(title: "Right", slider: $layout.right)
                SliderEditor(title: "Bottom", slider: $layout.bottom)
            }
            Section("Buttons along the top") {
                ForEach($layout.buttons) { $button in
                    HStack {
                        TextField("Label", text: $button.label).labelsHidden().frame(width: 110)
                        ActionEditor(action: $button.action)
                        Spacer(minLength: 0)
                        remove("Remove \(button.label)") { layout.buttons.removeAll { $0.id == button.id } }
                    }
                }
                .onMove { layout.buttons.move(fromOffsets: $0, toOffset: $1) }
                Button("Add button") { layout.buttons.append(PadButton("Button", .none)) }
                    .disabled(layout.buttons.count >= PadLayout.maxButtons)
            }
            Section("Shapes") {
                ForEach($layout.gestures) { $gesture in
                    HStack {
                        StrokePreview(points: gesture.samples.first ?? []).frame(width: 36, height: 36)
                        TextField("Name", text: $gesture.name).labelsHidden().frame(width: 100)
                        ActionEditor(action: $gesture.action)
                        Spacer(minLength: 0)
                        remove("Remove \(gesture.name)") { layout.gestures.removeAll { $0.id == gesture.id } }
                    }
                }
                Button("Teach a shape…") { model.startTeaching(layoutID: layout.id) }
            }
            Section {
                Button("Export…", action: export)
                if let exportError { Text(exportError).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
    }

    private func remove(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .accessibilityLabel(label)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(layout.name).\(LayoutFile.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try LayoutFile.export(layout).write(to: url, options: .atomic)
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct SliderEditor: View {
    let title: String
    @Binding var slider: SliderBinding?

    private enum Kind: String, CaseIterable {
        case off = "Off", volume = "Volume", brightness = "Brightness", zoom = "Zoom"
        case undoRedo = "Undo and redo", trackPosition = "Track position", keys = "Two shortcuts"
    }

    private var kind: Binding<Kind> {
        Binding {
            switch slider?.target {
            case nil: return .off
            case .volume: return .volume
            case .brightness: return .brightness
            case .zoom: return .zoom
            case .undoRedo: return .undoRedo
            case .trackPosition: return .trackPosition
            case .keys: return .keys
            }
        } set: { new in
            let target: SliderTarget
            switch new {
            case .off: slider = nil; return
            case .volume: target = .volume
            case .brightness: target = .brightness
            case .zoom: target = .zoom
            case .undoRedo: target = .undoRedo
            case .trackPosition: target = .trackPosition
            case .keys: target = .keys(decrease: KeyStroke(key: "left"), increase: KeyStroke(key: "right"))
            }
            slider = SliderBinding(target, sensitivity: slider?.sensitivity ?? 1, inverted: slider?.inverted ?? false)
        }
    }

    var body: some View {
        Picker(title, selection: kind) {
            ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        if let current = slider {
            if case .keys(let decrease, let increase) = current.target {
                HStack {
                    Text(title == "Bottom" ? "Left, then right" : "Down, then up").foregroundStyle(.secondary)
                    Spacer()
                    KeyRecorder(stroke: Binding { decrease } set: {
                        slider?.target = .keys(decrease: $0, increase: increase)
                    })
                    KeyRecorder(stroke: Binding { increase } set: {
                        slider?.target = .keys(decrease: decrease, increase: $0)
                    })
                }
            }
            HStack {
                Text("Speed").foregroundStyle(.secondary)
                Slider(value: Binding { current.sensitivity } set: { slider?.sensitivity = $0 }, in: 0.25...4)
                Toggle("Reverse", isOn: Binding { current.inverted } set: { slider?.inverted = $0 })
                    .toggleStyle(.checkbox)
            }
        }
    }
}

private struct AppSettings: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(model.library.appLayouts.keys.sorted { AppInfo.name($0) < AppInfo.name($1) }, id: \.self) { app in
                    HStack {
                        if let icon = AppInfo.icon(app) { Image(nsImage: icon).resizable().frame(width: 24, height: 24) }
                        Picker(AppInfo.name(app), selection: Binding {
                            model.library.appLayouts[app] ?? model.library.defaultLayoutID
                        } set: { model.library.appLayouts[app] = $0 }) {
                            ForEach(model.library.layouts) { Text($0.name).tag($0.id) }
                        }
                        Button { model.library.appLayouts[app] = nil } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(AppInfo.name(app))")
                    }
                }
                Button("Add app…") {
                    if let app = AppInfo.choose(), model.library.appLayouts[app] == nil {
                        model.library.appLayouts[app] = model.library.defaultLayoutID
                    }
                }
            } footer: {
                Text("Every other app uses the default layout.")
            }
        }
        .formStyle(.grouped)
    }
}

struct StrokePreview: View {
    let points: [PadPoint]

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                      let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return }
                let size = max(maxX - minX, maxY - minY, 0.0001)
                let scale = min(proxy.size.width, proxy.size.height) * 0.8 / size
                path.addLines(points.map {
                    CGPoint(x: proxy.size.width / 2 + ($0.x - (minX + maxX) / 2) * scale,
                            y: proxy.size.height / 2 - ($0.y - (minY + maxY) / 2) * scale)
                })
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct TeachingSheet: View {
    @ObservedObject var model: AppModel
    @State private var name = "New shape"
    @State private var action = PadAction.none

    var body: some View {
        let samples = model.teaching?.session.samples ?? []
        let finished = model.teaching?.isFinished ?? false
        VStack(alignment: .leading, spacing: 16) {
            Text("Teach a shape").font(.title2.bold())
            Text(model.teaching?.message ?? "").fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                ForEach(0..<TeachingSession.drawingsNeeded, id: \.self) { index in
                    StrokePreview(points: index < samples.count ? samples[index] : []).frame(width: 120, height: 90)
                }
            }
            if finished {
                HStack {
                    TextField("Name", text: $name).textFieldStyle(.roundedBorder).frame(width: 130)
                    ActionEditor(action: $action)
                }
            }
            HStack {
                Button("Start over") {
                    if let id = model.teaching?.layoutID { model.startTeaching(layoutID: id) }
                }
                .disabled(samples.isEmpty)
                Spacer()
                Button("Cancel", role: .cancel) { model.teaching = nil }
                Button("Save") { model.finishTeaching(name: name, action: action) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!finished || action == .none)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
