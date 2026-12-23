import XCTest
@testable import DockCore

final class LayoutTests: XCTestCase {
    let icons = Array(repeating: TileSpec(), count: 10)

    func testRestingDockIsCentered() {
        let f = DockLayout.frames(icons, base: 50, peak: 80, gap: 4, center: 500)
        XCTAssertEqual((f.first!.start + f.last!.end) / 2, 500, accuracy: 1e-9)
        XCTAssertTrue(f.allSatisfy { $0.size == 50 })
    }
    func testTileUnderPointerReachesPeakAndNeighboursTaper() {
        let rest = DockLayout.frames(icons, base: 50, peak: 80, gap: 4, center: 500)
        let f = DockLayout.frames(icons, base: 50, peak: 80, gap: 4, center: 500, pointer: rest[4].mid)
        XCTAssertEqual(f[4].size, 80, accuracy: 1e-9)
        XCTAssertGreaterThan(f[5].size, f[6].size)
        XCTAssertEqual(f[9].size, 50)
    }
    func testPointerStaysOnTheSameTileAndNothingOverlaps() {
        let rest = DockLayout.frames(icons, base: 50, peak: 120, gap: 4, center: 500)
        for x in stride(from: rest[0].start, through: rest[9].end, by: 0.5) {
            let f = DockLayout.frames(icons, base: 50, peak: 120, gap: 4, center: 500, pointer: x)
            if let i = rest.firstIndex(where: { x > $0.start && x < $0.end }) {
                XCTAssertTrue(f[i].start <= x && x <= f[i].end, "x=\(x)")
            }
            for (a, b) in zip(f, f.dropFirst()) { XCTAssertEqual(b.start - a.end, 4, accuracy: 1e-6) }
        }
    }
    func testMotionIsSmooth() {
        let rest = DockLayout.frames(icons, base: 50, peak: 120, gap: 4, center: 500)
        var last: [TileFrame]?
        for x in stride(from: rest[0].start, through: rest[9].end, by: 0.5) {
            let f = DockLayout.frames(icons, base: 50, peak: 120, gap: 4, center: 500, pointer: x)
            if let last { for (a, b) in zip(last, f) { XCTAssertLessThan(abs(a.start - b.start), 4, "jump at \(x)") } }
            last = f
        }
    }
    func testAmountZeroIsRestAndDividersDoNotGrow() {
        let specs = [TileSpec(), .divider, TileSpec()]
        let rest = DockLayout.frames(specs, base: 50, peak: 90, gap: 4, center: 0)
        XCTAssertEqual(DockLayout.frames(specs, base: 50, peak: 90, gap: 4, center: 0, pointer: 0, amount: 0), rest)
        XCTAssertEqual(DockLayout.frames(specs, base: 50, peak: 90, gap: 4, center: 0, pointer: 0)[1].size, 12.5)
    }
    func testHitAndEmpty() {
        let f = DockLayout.frames(icons, base: 50, peak: 50, gap: 4, center: 500)
        XCTAssertEqual(DockLayout.hit(f, at: f[3].end + 1, gap: 4), 3)
        XCTAssertNil(DockLayout.hit(f, at: f[9].end + 10, gap: 4))
        XCTAssertEqual(DockLayout.frames([], base: 50, peak: 80, gap: 4, center: 0, pointer: 1), [])
    }
    func testFitShrinks() {
        XCTAssertEqual(DockLayout.fittedBase(icons, base: 50, gap: 0, available: 400), 40)
        XCTAssertEqual(DockLayout.fittedBase(icons, base: 50, gap: 0, available: 4000), 50)
        XCTAssertEqual(DockLayout.fittedBase(icons, base: 50, gap: 0, available: 10), 20)
    }
    func testOverflowPagesCoverEverythingOnce() {
        for count in 0...12 { for cap in 1...6 {
            let n = WidgetOverflow.split(count: count, capacity: cap, mode: .pages, page: 0).pageCount
            let seen = (0..<n).flatMap { Array(WidgetOverflow.split(count: count, capacity: cap, mode: .pages, page: $0).visible) }
            XCTAssertEqual(seen, Array(0..<count))
        } }
        XCTAssertEqual(WidgetOverflow.split(count: 5, capacity: 3, mode: .pages, page: 3).page, 0)
        XCTAssertEqual(WidgetOverflow.split(count: 5, capacity: 3, mode: .stack, page: 7).visible, 0..<2)
        XCTAssertNoThrow(WidgetOverflow.split(count: 2, capacity: 0, mode: .stack, page: 0))
    }
}

final class ModelTests: XCTestCase {
    func testStateRoundTrip() throws {
        var s = DockState(); s.pinned = [.init(.app, path: "/Applications/A.app")]; s.widgets[0].data.count = 3
        XCTAssertEqual(try JSONDecoder().decode(DockState.self, from: JSONEncoder().encode(s)), s)
    }
    func testBadSettingsFallBackAndClamp() throws {
        let s = try JSONDecoder().decode(DockSettings.self, from: Data(#"{"iconSize":9999,"position":"top","autoHide":true}"#.utf8))
        XCTAssertEqual(s.iconSize, 96); XCTAssertEqual(s.position, .bottom); XCTAssertTrue(s.autoHide); XCTAssertTrue(s.showTrash)
    }
    func testPresetKeepsConfiguredWidgets() {
        var s = DockState(); s.widgets = [WidgetInstance(.note), WidgetInstance(.clock), WidgetInstance(.battery)]
        s.widgets[0].data.text = "keep me"
        let note = s.widgets[0], battery = s.widgets[2]
        s.apply(.system)
        XCTAssertEqual(s.widgets.first, note)
        XCTAssertTrue(s.widgets.contains(battery))
        XCTAssertFalse(s.widgets.contains { $0.kind == .clock })
        XCTAssertEqual(s.widgets.filter { $0.kind == .battery }.count, 1)
    }
    func testRecents() {
        var s = DockState(); s.pinned = [.init(.app, path: "/p")]
        for p in ["/a", "/b", "/p", "/c", "/r", "/a"] { s.noteLaunched(p) }
        XCTAssertEqual(s.visibleRecents(running: ["/r"]), ["/a", "/c", "/b"])
        s.settings.showRecents = false
        XCTAssertEqual(s.visibleRecents(running: []), [])
    }
    func testEveryWidgetHasTitleAndSymbol() {
        XCTAssertEqual(WidgetKind.allCases.count, 42)
        XCTAssertEqual(Set(WidgetKind.allCases.map(\.title)).count, 42)
        XCTAssertTrue(WidgetKind.allCases.allSatisfy { !$0.symbol.isEmpty })
    }
    func testSnapshotKeepsUnsetKeysUnset() throws {
        let s = SystemDockSnapshot(autohide: false)
        let back = try JSONDecoder().decode(SystemDockSnapshot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s); XCTAssertNil(back.autohideDelay)
        XCTAssertTrue(SystemDockSnapshot.hidden(effect: .genie).isOurs); XCTAssertFalse(s.isOurs)
    }
    func testDockImport() {
        let tiles: [[String: Any]] = [["tile-data": ["file-data": ["_CFURLString": "file:///Applications/My%20App.app/"]]], ["tile-type": "spacer-tile"]]
        XCTAssertEqual(SystemDockImport.paths(tiles), ["/Applications/My App.app"])
    }
}

final class LogicTests: XCTestCase {
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func testCalculator() {
        for (e, v) in [("2+3*4", 14.0), ("(2+3)*4", 20), ("-2^2", -4), ("2^3^2", 512), ("10%4", 2), ("1,000÷4", 250), ("2*-3", -6)] {
            XCTAssertEqual(Calculator.evaluate(e), v, e)
        }
        for e in ["", "1/0", "2+", "(1", "abc", "1 2 x", "1..2"] { XCTAssertNil(Calculator.evaluate(e), e) }
        XCTAssertNil(Calculator.evaluate(String(repeating: "(", count: 5000)))
        XCTAssertEqual(Calculator.format(0.1 + 0.2), "0.3"); XCTAssertEqual(Calculator.format(12), "12")
    }
    func testRunningClock() {
        let t = Date(timeIntervalSince1970: 1000); var c = RunningClock()
        c.toggle(at: t); XCTAssertEqual(c.elapsed(at: t + 5), 5)
        c.toggle(at: t + 5); XCTAssertEqual(c.elapsed(at: t + 99), 5)
        c.toggle(at: t + 100); XCTAssertEqual(c.elapsed(at: t + 101), 6)
    }
    func testPomodoro() {
        XCTAssertEqual(TimeLogic.pomodoro(elapsed: 0).phase, .focus)
        XCTAssertEqual(TimeLogic.pomodoro(elapsed: 25 * 60).phase, .rest)
        XCTAssertEqual(TimeLogic.pomodoro(elapsed: 115 * 60).phase, .longRest)
        XCTAssertEqual(TimeLogic.pomodoro(elapsed: 130 * 60).round, 1)
    }
    func testDates() {
        let d = { TimeLogic.parseTimestamp($0)! }
        XCTAssertEqual(d("1700000000"), d("1700000000000")); XCTAssertEqual(d("2023-11-14T22:13:20Z"), d("1700000000"))
        XCTAssertNil(TimeLogic.parseTimestamp("hello"))
        XCTAssertEqual(TimeLogic.daysUntil(d("2026-12-25T01:00:00Z"), from: d("2026-12-23T23:00:00Z"), calendar: utc), 2)
        XCTAssertEqual(TimeLogic.fraction(of: .day, at: d("2026-12-23T12:00:00Z"), calendar: utc), 0.5, accuracy: 1e-9)
        XCTAssertEqual(TimeLogic.moon(at: d("2024-04-08T18:21:00Z")).name, "New Moon") // solar eclipse
        XCTAssertEqual(TimeLogic.moon(at: d("2025-03-14T06:55:00Z")).name, "Full Moon") // lunar eclipse
        XCTAssertEqual(TimeLogic.clockText(3661), "1:01:01"); XCTAssertEqual(TimeLogic.clockText(59.9), "0:59")
    }
    func testConverterAndGenerator() {
        let t = UnitFamily.all.first { $0.name == "Temperature" }!
        XCTAssertEqual(t.convert(100, from: 0, to: 1), 212, accuracy: 1e-6)
        XCTAssertTrue(UnitFamily.all.allSatisfy { $0.units.count == $0.dimensions.count })
        let p = Generator.password(length: 16)
        XCTAssertEqual(p.count, 16); XCTAssertTrue(p.contains(where: \.isNumber)); XCTAssertNotEqual(p, Generator.password(length: 16))
    }
    func testTextTools() {
        XCTAssertEqual(TextTool.unique.apply("a\nb\na"), "a\nb"); XCTAssertNil(TextTool.json.apply("{nope"))
        XCTAssertEqual(TextTool.encode.apply("a b&c"), "a%20b%26c"); XCTAssertEqual(TextTool.unbase64.apply("aGk="), "hi")
        XCTAssertEqual(TextTool.counts("one two\nthree").words, 3)
    }
    func testCommandParsers() {
        let on = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=123)\t82%; charging; 0:41 remaining present: true"
        XCTAssertEqual(BatteryStatus.parse(on), .init(percent: 82, charging: true, pluggedIn: true, remaining: "0:41"))
        let off = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=1)\t55%; discharging; (no estimate) present: true"
        XCTAssertEqual(BatteryStatus.parse(off), .init(percent: 55, charging: false, pluggedIn: false, remaining: nil))
        XCTAssertNil(BatteryStatus.parse("Now drawing from 'AC Power'\n"))
        let g = GitStatus.parse("# branch.oid abc\n# branch.head main\n# branch.upstream origin/main\n# branch.ab +2 -1\n1 .M N... a\n? new\n")!
        XCTAssertEqual([g.ahead, g.behind, g.changed, g.untracked], [2, 1, 1, 1])
        XCTAssertEqual(DevServer.parse("p1\ncnode\nf1\nn*:3000\nf2\nn[::1]:3000\np2\ncSpotify\nn*:57621\n"), [.init(process: "node", port: 3000)])
        XCTAssertEqual(Track.parse("Music\nplaying\nSong\nArtist\n")?.playing, true); XCTAssertNil(Track.parse(""))
        XCTAssertEqual(GPULoad.parse(#""PerformanceStatistics" = {"Device Utilization %"=37,"x"=1}"#), 37)
        XCTAssertEqual(ByteText.short(1_500_000), "1.5 MB"); XCTAssertEqual(ByteText.short(12), "12 B")
        let sims = SimulatorDevice.parse(Data(#"{"devices":{"r":[{"udid":"1","name":"A","state":"Shutdown"},{"udid":"2","name":"B","state":"Booted"}]}}"#.utf8))
        XCTAssertEqual(sims.map(\.id), ["2", "1"])
    }
    func testAIUsage() {
        let since = TimeLogic.parseTimestamp("2026-12-23T00:00:00Z")!
        let line = { (id: String, day: String, out: Int) in Substring(#"{"timestamp":"2026-12-\#(day)T10:00:00.000Z","message":{"id":"\#(id)","usage":{"input_tokens":10,"cache_read_input_tokens":5,"output_tokens":\#(out)}}}"#) }
        let c = AIUsage.claude(lines: [line("a", "23", 1), line("a", "23", 7), line("b", "22", 100), "\"usage\" broken"], since: since)
        XCTAssertEqual([c.input, c.output], [15, 7])
        let x = AIUsage.codex(lines: [#"{"timestamp":"2026-12-23T10:00:00Z","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":3,"output_tokens":4}}}}"#], since: since)
        XCTAssertEqual(x.total, 7)
    }
    func testFolders() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dl = dir.appendingPathComponent("movie.mp4.download")
        try FileManager.default.createDirectory(at: dl, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(fromPropertyList: ["DownloadEntryProgressBytesSoFar": 25, "DownloadEntryProgressTotalToLoad": 100], format: .xml, options: 0)
        try plist.write(to: dl.appendingPathComponent("Info.plist"))
        try Data().write(to: dir.appendingPathComponent("b.zip.crdownload"))
        try Data().write(to: dir.appendingPathComponent(".hidden"))
        let d = FolderListing.downloads(in: FolderListing.read(dir)).sorted { $0.name < $1.name }
        XCTAssertEqual(d, [.init(name: "b.zip", fraction: nil), .init(name: "movie.mp4", fraction: 0.25)])
        let e = [("Résumé.pdf", 10.0), ("x.txt", 90_000), ("y.txt", 90_500)].map { FolderEntry(url: URL(fileURLWithPath: "/" + $0.0), date: Date(timeIntervalSince1970: $0.1), isDirectory: false) }
        let days = FolderListing.byDay(e, calendar: utc)
        XCTAssertEqual(days.map { $0.entries.map(\.name) }, [["y.txt", "x.txt"], ["Résumé.pdf"]])
        XCTAssertEqual(FolderListing.byDay(e, matching: "resume", calendar: utc).count, 1)
    }
}
