import SwiftUI
import IslandCore

struct TimerPage: View {
    @ObservedObject var service: TimerService
    @State private var minutes = 10

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach([1, 5, 15, 25, 60], id: \.self) { m in PillButton(Format.minutes(m)) { service.add(minutes: m) } }
                Spacer()
                IconButton(symbol: "minus", label: "Less") { minutes = max(1, minutes - 1) }
                PillButton(Format.minutes(minutes), symbol: "plus") { service.add(minutes: minutes) }
                IconButton(symbol: "plus", label: "More") { minutes = min(600, minutes + 1) }
            }
            if service.timers.isEmpty {
                EmptyPage(symbol: "timer", text: "Pick a length to start a timer.")
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    ScrollView {
                        VStack(spacing: 6) { ForEach(service.timers) { row($0, context.date) } }
                    }
                }
            }
        }
    }

    private func row(_ timer: CountdownTimer, _ now: Date) -> some View {
        HStack(spacing: 10) {
            Ring(value: timer.progress(at: now), lineWidth: 3).frame(width: 22, height: 22)
            Text(timer.hasRung ? "Done" : Format.clock(timer.remaining(at: now).rounded(.up)))
                .font(.system(size: 20, weight: .medium)).monospacedDigit()
            Text(timer.label).font(.system(size: 12)).opacity(0.6)
            Spacer()
            PillButton("+1 min") { service.addMinute(timer.id) }
            if !timer.hasRung {
                IconButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", label: timer.isRunning ? "Pause" : "Resume") {
                    service.toggle(timer.id)
                }
            }
            IconButton(symbol: "xmark", label: "Remove") { service.remove(timer.id) }
        }
    }
}

struct UpNextPage: View {
    @ObservedObject var service: CalendarService

    var body: some View {
        switch service.access {
        case .notAsked:
            EmptyPage(symbol: "calendar", text: "See today’s and tomorrow’s events here. They stay on this Mac.", button: "Allow Calendar") { service.requestAccess() }
        case .denied:
            EmptyPage(symbol: "calendar", text: "Calendar access is off.", button: "Open Settings") { openPrivacySettings("Calendars") }
        case .allowed where service.events.isEmpty:
            EmptyPage(symbol: "calendar", text: "Nothing else today or tomorrow.")
        case .allowed:
            TimelineView(.everyMinute) { context in
                ScrollView { VStack(spacing: 6) { ForEach(service.events) { row($0, context.date) } } }
            }
        }
    }

    private func row(_ event: AgendaEvent, _ now: Date) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.6)).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(time(event, now)).font(.system(size: 11)).opacity(0.6)
            }
            Spacer()
            if let link = event.link { PillButton("Join", symbol: "video.fill") { NSWorkspace.shared.open(link) } }
        }
    }

    private func time(_ event: AgendaEvent, _ now: Date) -> String {
        let day = Calendar.current.isDateInToday(event.start) || event.start < now ? "" : "Tomorrow, "
        if event.isAllDay { return day + "all day" }
        let range = event.start.formatted(date: .omitted, time: .shortened) + " – " + event.end.formatted(date: .omitted, time: .shortened)
        let soon = event.start.timeIntervalSince(now) < 3600 ? " · " + Agenda.countdown(to: event.start, now: now) : ""
        return day + range + soon
    }
}

struct NotesPage: View {
    @ObservedObject var service: NotesService
    var body: some View {
        TextEditor(text: $service.text)
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topLeading) {
                if service.text.isEmpty {
                    Text("Click to write").font(.system(size: 13)).opacity(0.4).padding(.leading, 13).padding(.top, 8).allowsHitTesting(false)
                }
            }
    }
}

struct KeepAwakePage: View {
    @ObservedObject var service: KeepAwakeService
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: service.isOn ? "cup.and.saucer.fill" : "cup.and.saucer").font(.system(size: 34))
            Text(status).font(.system(size: 13))
            HStack(spacing: 8) {
                ForEach([30, 60, 120, 300], id: \.self) { m in PillButton(Format.minutes(m)) { service.start(minutes: m) } }
                PillButton("Until I stop it") { service.start(minutes: nil) }
                if service.isOn { PillButton("Stop", symbol: "stop.fill") { service.stop() } }
            }
        }
        .frame(maxHeight: .infinity)
    }
    private var status: String {
        guard service.isOn else { return "Your Mac sleeps as usual." }
        return service.until.map { "Awake until \($0.formatted(date: .omitted, time: .shortened))" } ?? "Awake until you stop it"
    }
}

struct ColorPage: View {
    @ObservedObject var service: ColorService
    var body: some View {
        VStack(spacing: 12) {
            PillButton("Pick a Color", symbol: "eyedropper") { service.pick() }
            if let color = service.recent.first {
                HStack(spacing: 8) {
                    ForEach([color.hex, color.rgb, color.hsl], id: \.self) { text in
                        PillButton(text, symbol: "doc.on.doc") { copyToPasteboard(text) }
                    }
                }
                HStack(spacing: 8) {
                    ForEach(service.recent, id: \.self) { c in
                        Button { copyToPasteboard(c.hex) } label: {
                            Circle().fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue))
                                .overlay(Circle().stroke(.white.opacity(0.3))).frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain).help("Copy \(c.hex)").accessibilityLabel("Copy \(c.hex)")
                    }
                }
            } else {
                Text("Colors you pick are copied and kept here.").font(.system(size: 12)).opacity(0.7)
            }
        }
        .frame(maxHeight: .infinity)
    }
}
