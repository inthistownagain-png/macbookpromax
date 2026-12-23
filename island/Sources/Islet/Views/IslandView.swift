import SwiftUI
import IslandCore

struct IslandView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = model.geometry.size(for: model.shape)
        let corner: CGFloat = model.isOpen ? 26 : 12
        VStack(spacing: 0) {
            Group {
                if model.isOpen {
                    OpenIsland(model: model, settings: model.settings)
                        .padding(.top, model.geometry.notch.height)
                        .transition(.opacity)
                } else {
                    ClosedIsland(model: model)
                }
            }
            .frame(width: size.width, height: size.height)
            .background(Color.black)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { if !model.isOpen { model.open(model.activity?.kind.tab) } }
            .dropDestination(for: URL.self) { urls, _ in
                model.shelf.add(urls)
                model.open(.shelf)
                return true
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82), value: model.shape)
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}

/// What sits left and right of the notch: a sign for a moment, otherwise the live activity.
private struct ClosedIsland: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            if let sign = model.sign {
                wing(alignment: .leading) { Image(systemName: sign.symbol) }
                gap
                wing(alignment: .trailing) {
                    if let level = sign.level { Bar(value: level).frame(width: 60) } else { Text(sign.text) }
                }
                .accessibilityLabel("\(sign.kind.title): \(sign.text)")
            } else if let activity = model.activity {
                wing(alignment: .leading) { Image(systemName: activity.symbol) }
                gap
                wing(alignment: .trailing) {
                    HStack(spacing: 5) {
                        Text(activity.text).truncationMode(.tail)
                        if let progress = activity.progress { Ring(value: progress).frame(width: 12, height: 12) }
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
    }

    private var gap: some View { Color.clear.frame(width: model.geometry.notch.width) }

    private func wing<Content: View>(alignment: Alignment, @ViewBuilder content: () -> Content) -> some View {
        content().padding(.horizontal, 12).frame(width: NotchGeometry.activityWing, alignment: alignment)
    }
}

private struct OpenIsland: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings

    var body: some View {
        VStack(spacing: 10) {
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(model.tab)
            HStack(spacing: 2) {
                ForEach(settings.visibleTabs) { tab in
                    Button { model.tab = tab } label: {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 12))
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .background(tab == model.tab ? Color.white.opacity(0.18) : .clear, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(tab == model.tab ? 1 : 0.6)
                    .help(tab.title)
                    .accessibilityLabel(tab.title)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var page: some View {
        switch model.tab {
        case .home: HomePage(model: model)
        case .nowPlaying: NowPlayingPage(service: model.nowPlaying)
        case .lyrics: LyricsPage(player: model.nowPlaying, lyrics: model.lyrics, settings: settings)
        case .timer: TimerPage(service: model.timers)
        case .battery: BatteryPage(service: model.battery)
        case .upNext: UpNextPage(service: model.calendar)
        case .shelf: ShelfPage(service: model.shelf)
        case .clipboard: ClipboardPage(service: model.clipboard, settings: settings)
        case .notes: NotesPage(service: model.notes)
        case .terminal: TerminalPage(service: model.terminal)
        case .aiUsage: UsagePage(service: model.usage)
        case .colorPicker: ColorPage(service: model.colors)
        case .keepAwake: KeepAwakePage(service: model.awake)
        case .mirror: MirrorPage(service: model.mirror)
        case .downloads: DownloadsPage(service: model.downloads, settings: settings)
        case .devices: DevicesPage(service: model.devices)
        case .stats: StatsPage(service: model.stats)
        }
    }
}
