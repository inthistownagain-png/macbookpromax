import Foundation

public struct AgendaEvent: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var link: URL?
    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, link: URL? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.isAllDay = isAllDay; self.link = link
    }
}

public enum Agenda {
    /// The meeting to show beside the notch: starting within `lead`, or begun under five minutes ago.
    public static func imminent(_ events: [AgendaEvent], now: Date, lead: TimeInterval = 15 * 60) -> AgendaEvent? {
        events.filter { !$0.isAllDay && $0.start.timeIntervalSince(now) <= lead
            && $0.start.timeIntervalSince(now) > -300 && $0.end > now }
            .min { $0.start < $1.start }
    }

    public static func countdown(to start: Date, now: Date) -> String {
        let m = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        return m <= 0 ? "Now" : "in \(Format.minutes(m))"
    }

    private static let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]

    /// First video call link found in an event's URL, location or notes.
    public static func callLink(in fields: [String?]) -> URL? {
        for field in fields.compactMap({ $0 }) {
            for word in field.components(separatedBy: CharacterSet(charactersIn: " \n\r\t<>\"'()[]")) {
                guard word.lowercased().hasPrefix("https://"), let url = URL(string: word),
                      let host = url.host?.lowercased() else { continue }
                if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }
}
