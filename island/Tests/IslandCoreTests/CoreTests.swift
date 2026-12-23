import XCTest
@testable import IslandCore

final class CoreTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testTabs() {
        XCTAssertEqual(IslandTab.allCases.count, 17)
        XCTAssertEqual(IslandTab.allCases.filter(\.acceptsKeyboard), [.clipboard, .notes, .terminal])
    }

    func testNotchGeometry() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let g = NotchGeometry(screen: screen, topInset: 32, leftArea: CGRect(x: 0, y: 950, width: 663, height: 32),
                              rightArea: CGRect(x: 849, y: 950, width: 663, height: 32))
        XCTAssertTrue(g.hasNotch)
        XCTAssertEqual(g.notch, CGRect(x: 663, y: 950, width: 186, height: 32))
        XCTAssertEqual(g.frame(for: .activity).midX, 756)
        XCTAssertTrue(g.contains(CGPoint(x: 756, y: 982), shape: .closed)) // pushed against the edge
        XCTAssertFalse(g.contains(CGPoint(x: 756, y: 900), shape: .closed))
        XCTAssertTrue(g.contains(CGPoint(x: 756, y: 900), shape: .open))
    }

    func testPillOnSecondDisplay() {
        let g = NotchGeometry(screen: CGRect(x: -1920, y: 200, width: 1920, height: 1080), topInset: 0, leftArea: nil, rightArea: nil)
        XCTAssertFalse(g.hasNotch)
        XCTAssertEqual(g.notch.midX, -960)
        XCTAssertEqual(g.notch.maxY, 1280)
        XCTAssertEqual(g.frame(for: .open).maxY, 1280)
    }

    func testTimerPauseResumeAndRingsOnce() {
        var t = CountdownTimer(duration: 60, now: t0)
        t.pause(at: t0 + 20)
        XCTAssertEqual(t.remaining(at: t0 + 500), 40)
        XCTAssertFalse(t.ringIfNeeded(at: t0 + 500))
        t.resume(at: t0 + 500)
        XCTAssertEqual(t.remaining(at: t0 + 510), 30)
        XCTAssertEqual(t.progress(at: t0 + 510), 0.5, accuracy: 0.001)
        XCTAssertTrue(t.ringIfNeeded(at: t0 + 540))
        XCTAssertFalse(t.ringIfNeeded(at: t0 + 541))
        t.resume(at: t0 + 542)
        XCTAssertFalse(t.isRunning)
    }

    func testTimerAddAndSurvivesSaving() throws {
        var t = CountdownTimer(label: "Tea", duration: 60, now: t0)
        t.add(60, at: t0 + 30)
        let back = try JSONDecoder().decode(CountdownTimer.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back, t)
        XCTAssertEqual(back.remaining(at: t0 + 30), 90)
        XCTAssertGreaterThanOrEqual(back.progress(at: t0 + 30), 0)
    }

    func testLRC() {
        let lines = LRC.parse("[ar:Someone]\n[offset:500]\n[00:10.50]One\r\n[00:05.00][01:00]Again\n[Chorus] no time\nplain")
        XCTAssertEqual(lines, [LyricLine(time: 4.5, text: "Again"), LyricLine(time: 10, text: "One"), LyricLine(time: 59.5, text: "Again")])
        XCTAssertNil(LRC.currentIndex(in: lines, at: 1))
        XCTAssertEqual(LRC.currentIndex(in: lines, at: 10), 1)
        XCTAssertEqual(LRC.currentIndex(in: lines, at: 999), 2)
        XCTAssertNil(LRC.currentIndex(in: [], at: 5))
    }

    func testLyricsURL() {
        let url = LRCLIB.url(for: Track(title: "A+B & C", artist: "Zoë", album: "Secret", duration: 200.4))
        XCTAssertEqual(url?.absoluteString, "https://lrclib.net/api/get?track_name=A%2BB%20%26%20C&artist_name=Zo%C3%AB&duration=200")
        XCTAssertNil(LRCLIB.url(for: Track(title: "x", artist: "")))
    }

    func testPlayerOutput() {
        let s = "\u{1F}"
        let spotify = PlayerScript.parse(["T", "A", "L", "200000", "12,5", "playing"].joined(separator: s) + "\n", player: .spotify, now: t0)
        XCTAssertEqual(spotify?.track.duration, 200)
        XCTAssertEqual(spotify?.position(at: t0 + 2), 14.5)
        XCTAssertEqual(spotify?.position(at: t0 + 9999), 200)
        let music = PlayerScript.parse(["T", "A", "L", "180.5", "10", "paused"].joined(separator: s), player: .music, now: t0)
        XCTAssertEqual(music?.position(at: t0 + 50), 10)
        XCTAssertNil(PlayerScript.parse("", player: .music, now: t0))
    }

    func testClipboard() {
        var h = ClipboardHistory(limit: 2)
        h.add("  \n", at: t0)
        h.add("one", at: t0 + 1)
        h.togglePin(h.clips[0].id)
        for (i, s) in ["two", "three", "four", "three"].enumerated() { h.add(s, at: t0 + Double(i + 2)) }
        XCTAssertEqual(h.search("").map(\.text), ["one", "three", "four"])
        XCTAssertEqual(h.search("REE t").map(\.text), ["three"])
        h.clearUnpinned()
        XCTAssertEqual(h.clips.map(\.text), ["one"])
        XCTAssertTrue(ClipboardHistory.isPrivate(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertFalse(ClipboardHistory.isPrivate(types: ["public.utf8-plain-text"]))
    }

    func testTokenUsage() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let now = ISO8601DateFormatter().date(from: "2026-12-23T12:00:00Z")!
        func claude(_ day: String, _ id: String, _ out: Int) -> String {
            #"{"timestamp":"2026-12-\#(day)T10:00:00.123Z","requestId":"r","message":{"id":"\#(id)","usage":{"input_tokens":10,"output_tokens":\#(out),"cache_read_input_tokens":100}}}"#
        }
        let lines = [claude("23", "a", 1), claude("23", "a", 5), claude("17", "b", 5), claude("16", "c", 5), "not json \"usage\""]
        var entries = lines.compactMap { TokenUsage.parse(line: $0, tool: .claudeCode) }
        XCTAssertEqual(entries.count, 4)
        let codex = #"{"timestamp":"2026-12-23T09:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":50,"cached_input_tokens":40,"output_tokens":7}}}}"#
        entries.append(TokenUsage.parse(line: codex, tool: .codex)!)
        XCTAssertNil(TokenUsage.parse(line: #"{"timestamp":"2026-12-23T09:00:00Z","payload":{"type":"token_count","info":null}}"#, tool: .codex))
        let totals = TokenUsage.totals(entries, now: now, calendar: utc)
        XCTAssertEqual(totals[.claudeCode]?.today, 115)
        XCTAssertEqual(totals[.claudeCode]?.week, 230)
        XCTAssertEqual(totals[.codex]?.today, 57)
    }

    func testDownloads() throws {
        XCTAssertEqual(DownloadRules.finalName(ofPartial: "a.zip.crdownload"), "a.zip")
        XCTAssertEqual(DownloadRules.finalName(ofPartial: "Unconfirmed 123.crdownload"), "Download")
        XCTAssertNil(DownloadRules.finalName(ofPartial: "a.zip"))
        let plist = try PropertyListSerialization.data(fromPropertyList: ["DownloadEntryProgressBytesSoFar": 50, "DownloadEntryProgressTotalToLoad": 200], format: .xml, options: 0)
        let p = DownloadRules.safariProgress(plist)
        XCTAssertEqual(p?.done, 50)
        XCTAssertEqual(p?.total, 200)
        XCTAssertNil(DownloadRules.safariProgress(Data()))
    }

    func testBluetooth() {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"My AirPods Pro":{"device_minorType":"Headphones","device_batteryLevelLeft":"81%","device_batteryLevelRight":"79 %","device_batteryLevelCase":"12%"}}],"device_not_connected":[{"Old Mouse":{"device_minorType":"Mouse"}}]}]}"#
        let d = BluetoothReport.connected(Data(json.utf8))
        XCTAssertEqual(d.map(\.name), ["My AirPods Pro"])
        XCTAssertEqual(d[0].batteries, ["Left": 81, "Right": 79, "Case": 12])
        XCTAssertEqual(d[0].lowest, 79)
        XCTAssertTrue(d[0].isHeadphones)
        XCTAssertEqual(BluetoothReport.connected(Data("x".utf8)), [])
    }

    func testStats() {
        XCTAssertEqual(CPUTicks(busy: 30, idle: 170).load(since: CPUTicks(busy: 10, idle: 110)), 0.25)
        XCTAssertEqual(CPUTicks(busy: 1, idle: 1).load(since: CPUTicks(busy: 10, idle: 1)), 0)
        var r = ByteRate()
        XCTAssertEqual(r.update(1000, at: t0), 0)
        XCTAssertEqual(r.update(3000, at: t0 + 2), 1000)
        XCTAssertEqual(r.update(10, at: t0 + 3), 0)
    }

    func testColors() {
        let c = PickedColor(red: 1, green: 0.5, blue: 0)
        XCTAssertEqual([c.hex, c.rgb, c.hsl], ["#FF8000", "rgb(255, 128, 0)", "hsl(30, 100%, 50%)"])
        XCTAssertEqual(PickedColor(red: 1, green: 1, blue: 1).hsl, "hsl(0, 0%, 100%)")
        XCTAssertEqual(PickedColor(red: 1, green: 0, blue: 0.5).hsl, "hsl(330, 100%, 50%)")
        let red = PickedColor(red: 1, green: 0, blue: 0)
        XCTAssertEqual(PickedColor.remember(c, in: [red, c]), [c, red])
    }

    func testAgenda() {
        let all = AgendaEvent(id: "0", title: "Day", start: t0, end: t0 + 86400, isAllDay: true)
        let soon = AgendaEvent(id: "1", title: "Soon", start: t0 + 600, end: t0 + 1200)
        let late = AgendaEvent(id: "2", title: "Late", start: t0 + 3600, end: t0 + 7200)
        XCTAssertEqual(Agenda.imminent([all, late, soon], now: t0)?.id, "1")
        XCTAssertEqual(Agenda.imminent([soon], now: t0 + 700)?.id, "1")
        XCTAssertNil(Agenda.imminent([soon], now: t0 + 1000))
        XCTAssertEqual(Agenda.countdown(to: soon.start, now: t0), "in 10 min")
        XCTAssertEqual(Agenda.countdown(to: t0, now: t0 + 30), "Now")
        XCTAssertEqual(Agenda.callLink(in: [nil, "Room 4", "Join <https://us02web.zoom.us/j/123?pwd=x> now"])?.host, "us02web.zoom.us")
        XCTAssertNil(Agenda.callLink(in: ["https://notzoom.us.evil.com/x", "https://example.com"]))
    }

    func testActivityOrder() {
        let play = LiveActivity(kind: .playback, symbol: "", text: "")
        let timer = LiveActivity(kind: .timer, symbol: "", text: "")
        let pods = LiveActivity(kind: .headphones, symbol: "", text: "", expires: t0 + 4)
        let all = Set(ActivityKind.allCases)
        XCTAssertEqual(ActivityArbiter.pick(from: [play, timer, pods], enabled: all, now: t0)?.kind, .headphones)
        XCTAssertEqual(ActivityArbiter.pick(from: [play, timer, pods], enabled: all, now: t0 + 5)?.kind, .timer)
        XCTAssertEqual(ActivityArbiter.pick(from: [play, timer], enabled: [.playback], now: t0)?.kind, .playback)
        XCTAssertNil(ActivityArbiter.pick(from: [], enabled: all, now: t0))
    }

    func testSignsAndChanges() {
        XCTAssertEqual(Sign.volume(0.5, muted: true).level, 0)
        XCTAssertEqual(Sign.volume(0.5, muted: false).text, "50%")
        XCTAssertEqual(Sign.brightness(1.4).level, 1)
        var d = ChangeDetector<Bool>()
        XCTAssertFalse(d.changed(true))
        XCTAssertFalse(d.changed(true))
        XCTAssertTrue(d.changed(false))
    }

    func testFormat() {
        XCTAssertEqual([65, 3661, -5, .infinity].map(Format.clock), ["1:05", "1:01:01", "0:00", "0:00"])
        XCTAssertEqual([999, 1500, 999_999, 250_000_000].map(Format.bytes), ["999 B", "1.5 KB", "1.0 MB", "250 MB"])
        XCTAssertEqual([999, 1234, 2_500_000].map(Format.count), ["999", "1.2K", "2.5M"])
        XCTAssertEqual([5, 60, 95].map(Format.minutes), ["5 min", "1 h", "1 h 35 min"])
    }

    func testFocusFile() {
        XCTAssertEqual(FocusFile.isOn(Data(#"{"data":[{"storeAssertionRecords":[{}]}]}"#.utf8)), true)
        XCTAssertEqual(FocusFile.isOn(Data(#"{"data":[{}]}"#.utf8)), false)
        XCTAssertNil(FocusFile.isOn(Data("[]".utf8)))
    }

    func testStoreKeepsUnreadableFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JSONStore(folder: dir)
        try store.save(["a"], "x")
        XCTAssertEqual(store.load([String].self, "x"), ["a"])
        XCTAssertNil(store.load([Int].self, "x"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("x.json.unreadable").path))
    }
}
