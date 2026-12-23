import SwiftUI
import IslandCore

struct HomePage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.date, format: .dateTime.hour().minute()).font(.system(size: 42, weight: .light))
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 13)).opacity(0.7)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                HomeRows(model: model, player: model.nowPlaying, timers: model.timers, battery: model.battery, calendar: model.calendar)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct HomeRows: View {
    var model: AppModel
    @ObservedObject var player: NowPlayingService
    @ObservedObject var timers: TimerService
    @ObservedObject var battery: BatteryService
    @ObservedObject var calendar: CalendarService

    var body: some View {
        row(.nowPlaying, player.playback?.track.title ?? "Nothing playing")
        row(.upNext, calendar.events.first(where: { !$0.isAllDay })?.title ?? "Nothing coming up")
        row(.timer, timers.timers.isEmpty ? "No timers" : timers.timers.count == 1 ? "1 timer" : "\(timers.timers.count) timers")
        if let reading = battery.reading {
            row(.battery, Format.percent(reading.level) + (reading.isPluggedIn ? ", plugged in" : ""))
        }
    }

    @ViewBuilder private func row(_ tab: IslandTab, _ text: String) -> some View {
        if model.settings.visibleTabs.contains(tab) {
            Button { model.tab = tab } label: {
                HStack(spacing: 8) {
                    Image(systemName: tab.symbol).frame(width: 18)
                    Text(text).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct NowPlayingPage: View {
    @ObservedObject var service: NowPlayingService

    var body: some View {
        if let playback = service.playback {
            HStack(spacing: 18) {
                artwork
                VStack(alignment: .leading, spacing: 6) {
                    Text(playback.track.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(playback.track.artist).font(.system(size: 13)).opacity(0.7).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        progress(playback, at: context.date)
                    }
                    HStack(spacing: 22) {
                        IconButton(symbol: "backward.fill", label: "Previous", size: 16) { service.send(.previous) }
                        IconButton(symbol: playback.isPlaying ? "pause.fill" : "play.fill",
                                   label: playback.isPlaying ? "Pause" : "Play", size: 22) { service.send(.playPause) }
                        IconButton(symbol: "forward.fill", label: "Next", size: 16) { service.send(.next) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        } else if service.isDenied {
            EmptyPage(symbol: "music.note", text: "\(appName) needs Automation access to see what Music or Spotify is playing.",
                      button: "Open Settings") { openPrivacySettings("Automation") }
        } else {
            EmptyPage(symbol: "music.note", text: "Play something in Music or Spotify and it will show up here.")
        }
    }

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.12))
            if let image = service.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: 36)).opacity(0.5)
            }
        }
        .frame(width: 140, height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func progress(_ playback: Playback, at date: Date) -> some View {
        let position = playback.position(at: date), length = playback.track.duration
        return VStack(spacing: 3) {
            GeometryReader { g in
                Bar(value: length > 0 ? position / length : 0)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { drag in
                        guard length > 0, g.size.width > 0 else { return }
                        service.send(.seek(length * min(max(drag.location.x / g.size.width, 0), 1)))
                    })
            }
            .frame(height: 14)
            HStack {
                Text(Format.clock(position))
                Spacer()
                Text(length > 0 ? Format.clock(length) : "")
            }
            .font(.system(size: 10)).monospacedDigit().opacity(0.6)
        }
    }
}

struct LyricsPage: View {
    @ObservedObject var player: NowPlayingService
    @ObservedObject var lyrics: LyricsService
    @ObservedObject var settings: Settings

    var body: some View {
        content
            .onAppear { load(player.playback?.track) }
            .onChange(of: player.playback?.track) { _, track in load(track) }
    }

    private func load(_ track: Track?) { if settings.values.fetchLyrics { lyrics.load(track) } }

    @ViewBuilder private var content: some View {
        if !settings.values.fetchLyrics {
            EmptyPage(symbol: "quote.bubble", text: "Lyrics come from lrclib.net. Only the title, artist and length are sent.",
                      button: "Turn On Lyrics") {
                settings.values.fetchLyrics = true
                lyrics.load(player.playback?.track)
            }
        } else if let playback = player.playback {
            switch lyrics.state {
            case .idle, .loading: ProgressView().controlSize(.small)
            case .synced(let lines): SyncedLyrics(lines: lines, playback: playback)
            case .plain(let text): ScrollView { Text(text).font(.system(size: 13)).frame(maxWidth: .infinity) }
            case .none: EmptyPage(symbol: "quote.bubble", text: "No lyrics found for “\(playback.track.title)”.")
            case .failed: EmptyPage(symbol: "wifi.exclamationmark", text: "Couldn’t reach the lyrics service.", button: "Try Again") {
                lyrics.load(playback.track, retry: true)
            }
            }
        } else {
            EmptyPage(symbol: "quote.bubble", text: "Play a song to see its lyrics.")
        }
    }
}

private struct SyncedLyrics: View {
    var lines: [LyricLine]
    var playback: Playback

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let current = LRC.currentIndex(in: lines, at: playback.position(at: context.date))
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(lines.indices, id: \.self) { i in
                            Text(lines[i].text.isEmpty ? "♪" : lines[i].text)
                                .font(.system(size: 16, weight: .semibold))
                                .multilineTextAlignment(.center)
                                .opacity(i == current ? 1 : 0.35)
                                .frame(maxWidth: .infinity)
                                .id(i)
                        }
                    }
                    .padding(.vertical, 80)
                }
                .onAppear { proxy.scrollTo(current ?? 0, anchor: .center) }
                .onChange(of: current) { _, i in withAnimation { proxy.scrollTo(i ?? 0, anchor: .center) } }
            }
        }
    }
}
