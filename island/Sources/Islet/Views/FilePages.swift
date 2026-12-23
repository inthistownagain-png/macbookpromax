import SwiftUI
import IslandCore

struct ShelfPage: View {
    @ObservedObject var service: ShelfService
    var body: some View {
        if service.items.isEmpty {
            EmptyPage(symbol: "tray", text: "Drag files onto the island to keep them handy. They stay where they are on your Mac.")
        } else {
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { ForEach(service.items) { ShelfTile(item: $0, service: service) } }
                }
                HStack {
                    PillButton("AirDrop All", symbol: "dot.radiowaves.left.and.right") { service.airDrop() }
                    Spacer()
                    PillButton("Clear Shelf") { service.clear() }
                }
            }
        }
    }
}

private struct ShelfTile: View {
    var item: ShelfService.Item
    var service: ShelfService
    var body: some View {
        let url = item.url
        VStack(spacing: 4) {
            Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()).resizable().frame(width: 64, height: 64)
            Text(url?.lastPathComponent ?? "Missing file").font(.system(size: 11)).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(width: 96, height: 120)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .topTrailing) { IconButton(symbol: "xmark.circle.fill", label: "Take off the shelf") { service.remove(item.id) } }
        .onTapGesture(count: 2) { if let url { NSWorkspace.shared.open(url) } }
        .onDrag { url.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
    }
}

struct ClipboardPage: View {
    @ObservedObject var service: ClipboardService
    @ObservedObject var settings: Settings
    @State private var query = ""
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Search", text: $query).textFieldStyle(.plain).font(.system(size: 12))
                    .padding(.horizontal, 12).padding(.vertical, 6).background(.white.opacity(0.12), in: Capsule())
                PillButton("Clear") { service.clear() }
            }
            let clips = service.history.search(query)
            if !settings.values.clipboardHistory {
                EmptyPage(symbol: "doc.on.clipboard", text: "Clipboard history is off.", button: "Turn On") { settings.values.clipboardHistory = true }
            } else if clips.isEmpty {
                EmptyPage(symbol: "doc.on.clipboard", text: query.isEmpty ? "Text you copy shows up here." : "No matches.")
            } else {
                ScrollView { LazyVStack(spacing: 4) { ForEach(clips) { row($0) } } }
            }
        }
    }

    private func row(_ clip: Clip) -> some View {
        HStack(spacing: 6) {
            Button { service.copy(clip) } label: {
                Text(clip.text.prefix(300).split(whereSeparator: \.isNewline).joined(separator: " "))
                    .font(.system(size: 12)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Copy")
            IconButton(symbol: clip.pinned ? "pin.fill" : "pin", label: clip.pinned ? "Unpin" : "Pin") { service.togglePin(clip.id) }
            IconButton(symbol: "xmark", label: "Delete") { service.remove(clip.id) }
        }
        .padding(.horizontal, 10).padding(.vertical, 2)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct DownloadsPage: View {
    @ObservedObject var service: DownloadsService
    @ObservedObject var settings: Settings
    var body: some View {
        if !settings.values.watchDownloads {
            EmptyPage(symbol: "arrow.down.circle", text: "Follow downloads and reach recent files.", button: "Watch Downloads Folder") {
                settings.values.watchDownloads = true
                service.refresh()
            }
        } else if service.isDenied {
            EmptyPage(symbol: "arrow.down.circle", text: "Access to the Downloads folder is off.", button: "Open Settings") {
                openPrivacySettings("FilesAndFolders")
            }
        } else if service.items.isEmpty {
            EmptyPage(symbol: "arrow.down.circle", text: "Your Downloads folder is empty.")
        } else {
            ScrollView { LazyVStack(spacing: 4) { ForEach(service.items) { row($0) } } }
        }
    }

    private func row(_ item: DownloadItem) -> some View {
        let url = URL(fileURLWithPath: item.path)
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                if let progress = item.progress { Bar(value: progress) }
            }
            Spacer()
            if item.bytes > 0 { Text(Format.bytes(Double(item.bytes))).font(.system(size: 11)).opacity(0.6) }
            IconButton(symbol: "magnifyingglass", label: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if !item.inProgress { NSWorkspace.shared.open(url) } }
        .onDrag { (item.inProgress ? nil : NSItemProvider(contentsOf: url)) ?? NSItemProvider() }
    }
}
