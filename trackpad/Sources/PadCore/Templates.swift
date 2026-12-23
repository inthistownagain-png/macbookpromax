import Foundation

public struct LayoutTemplate: Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let group: String
    /// The app this template suits, if it is for one app.
    public let bundleID: String?
    let layout: PadLayout

    public func makeLayout() -> PadLayout {
        var copy = layout
        copy.id = UUID()
        for i in copy.buttons.indices { copy.buttons[i].id = UUID() }
        return copy
    }
}

public enum Templates {
    private static func key(_ text: String) -> KeyStroke {
        guard let stroke = KeyStroke(text) else { preconditionFailure("Bad key in template: \(text)") }
        return stroke
    }

    private static func slide(_ decrease: String, _ increase: String) -> SliderBinding {
        SliderBinding(.keys(decrease: key(decrease), increase: key(increase)))
    }

    private static func make(_ name: String, _ group: String, app: String? = nil,
                             left: SliderBinding? = SliderBinding(.brightness),
                             right: SliderBinding? = SliderBinding(.volume),
                             bottom: SliderBinding? = SliderBinding(.undoRedo),
                             _ buttons: [(String, PadAction)]) -> LayoutTemplate {
        let layout = PadLayout(name: name, left: left, right: right, bottom: bottom,
                               buttons: buttons.map { PadButton($0.0, $0.1) })
        return LayoutTemplate(name: name, group: group, bundleID: app, layout: layout)
    }

    private static func k(_ text: String) -> PadAction { .keys(key(text)) }

    public static let everyday = make("Everyday", "General", bottom: SliderBinding(.zoom), [
        ("Play", .system(.playPause)), ("Mission Control", .system(.missionControl)),
        ("Desktop", .system(.showDesktop)), ("Screenshot", .system(.screenshotArea)),
    ])

    public static let all: [LayoutTemplate] = [
        everyday,
        make("Media", "General", bottom: SliderBinding(.trackPosition), [
            ("Back", .system(.previousTrack)), ("Play", .system(.playPause)),
            ("Next", .system(.nextTrack)), ("Mute", .system(.mute)),
        ]),
        make("Editing", "General", left: SliderBinding(.zoom), [
            ("Cut", k("cmd+x")), ("Copy", k("cmd+c")), ("Paste", k("cmd+v")),
            ("Select all", k("cmd+a")), ("Find", k("cmd+f")), ("Save", k("cmd+s")),
        ]),
        make("Presenting", "General", bottom: slide("left", "right"), [
            ("Previous", k("left")), ("Next", k("right")), ("End", k("escape")),
        ]),
        make("Reading", "General", left: SliderBinding(.zoom), bottom: slide("pageup", "pagedown"), [
            ("Top", k("cmd+up")), ("Find", k("cmd+f")), ("Bottom", k("cmd+down")),
        ]),
        make("Windows", "General", bottom: slide("cmd+shift+`", "cmd+`"), [
            ("Mission Control", .system(.missionControl)), ("Desktop", .system(.showDesktop)),
            ("Minimize", k("cmd+m")), ("Hide", k("cmd+h")), ("Lock", .system(.lockScreen)),
        ]),
        make("Safari", "Browsers", app: "com.apple.Safari", left: SliderBinding(.zoom),
             bottom: slide("ctrl+shift+tab", "ctrl+tab"), [
            ("Back", k("cmd+[")), ("Forward", k("cmd+]")), ("New tab", k("cmd+t")),
            ("Close tab", k("cmd+w")), ("Reopen", k("cmd+shift+t")), ("Reload", k("cmd+r")),
        ]),
        make("Chrome", "Browsers", app: "com.google.Chrome", left: SliderBinding(.zoom),
             bottom: slide("ctrl+shift+tab", "ctrl+tab"), [
            ("Back", k("cmd+[")), ("Forward", k("cmd+]")), ("New tab", k("cmd+t")),
            ("Close tab", k("cmd+w")), ("Reopen", k("cmd+shift+t")), ("Reload", k("cmd+r")),
        ]),
        make("Finder", "Apple apps", app: "com.apple.finder", [
            ("New window", k("cmd+n")), ("New folder", k("cmd+shift+n")), ("Up", k("cmd+up")),
            ("Quick Look", k("space")), ("Get info", k("cmd+i")), ("Trash", k("cmd+delete")),
        ]),
        make("Mail", "Apple apps", app: "com.apple.mail", bottom: slide("up", "down"), [
            ("New", k("cmd+n")), ("Reply", k("cmd+r")), ("Reply all", k("cmd+shift+r")),
            ("Forward", k("cmd+shift+f")), ("Send", k("cmd+shift+d")),
        ]),
        make("Notes", "Apple apps", app: "com.apple.Notes", [
            ("New note", k("cmd+n")), ("Checklist", k("cmd+shift+l")), ("Bold", k("cmd+b")),
            ("Title", k("cmd+shift+t")), ("Heading", k("cmd+shift+h")),
        ]),
        make("Preview", "Apple apps", app: "com.apple.Preview", left: SliderBinding(.zoom),
             bottom: slide("pageup", "pagedown"), [
            ("Rotate left", k("cmd+l")), ("Rotate right", k("cmd+r")), ("Actual size", k("cmd+0")),
            ("Fit", k("cmd+9")),
        ]),
        make("Music", "Apple apps", app: "com.apple.Music", bottom: SliderBinding(.trackPosition), [
            ("Back", .system(.previousTrack)), ("Play", .system(.playPause)), ("Next", .system(.nextTrack)),
        ]),
        make("Xcode", "Developer", app: "com.apple.dt.Xcode", [
            ("Run", k("cmd+r")), ("Stop", k("cmd+.")), ("Build", k("cmd+b")), ("Test", k("cmd+u")),
            ("Open quickly", k("cmd+shift+o")), ("Comment", k("cmd+/")),
        ]),
        make("VS Code", "Developer", app: "com.microsoft.VSCode", left: SliderBinding(.zoom), [
            ("Commands", k("cmd+shift+p")), ("Go to file", k("cmd+p")), ("Terminal", k("ctrl+`")),
            ("Side bar", k("cmd+b")), ("Comment", k("cmd+/")), ("Save", k("cmd+s")),
        ]),
        make("Terminal", "Developer", app: "com.apple.Terminal", left: SliderBinding(.zoom),
             bottom: slide("up", "down"), [
            ("New tab", k("cmd+t")), ("Clear", k("cmd+k")), ("Stop", k("ctrl+c")), ("Find", k("cmd+f")),
        ]),
    ]
}
