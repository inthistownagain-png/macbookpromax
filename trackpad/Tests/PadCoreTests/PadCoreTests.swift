import XCTest
import CMultitouch
@testable import PadCore

private func frame(_ touches: (Int, Double, Double)..., device: Int = 0) -> TouchFrame {
    TouchFrame(device: device, aspect: 1.6, touches: touches.map { PadTouch(id: $0.0, position: PadPoint($0.1, $0.2)) })
}

final class GestureEngineTests: XCTestCase {
    private func started(edges: Set<PadEdge> = [.left, .right, .bottom], buttons: Int = 4) -> GestureEngine {
        var engine = GestureEngine()
        engine.begin(edges: edges, buttonCount: buttons)
        return engine
    }

    func testNothingHappensWhileInactive() {
        var engine = GestureEngine()
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.5))), [])
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.9))), [])
    }

    func testSliderReportsTravelAfterDeadZone() {
        var engine = started()
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.5))), [])
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.505))), [])
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.52))), [.sliderBegan(.left)])
        guard case .sliderMoved(.left, let delta)? = engine.process(frame((1, 0.05, 0.62))).first else { return XCTFail() }
        XCTAssertEqual(delta, 0.1, accuracy: 1e-9)
        XCTAssertEqual(engine.process(frame()), [.sliderEnded(.left)])
    }

    func testSliderKeepsItsFingerOutsideTheStrip() {
        var engine = started()
        _ = engine.process(frame((1, 0.95, 0.3)))
        _ = engine.process(frame((1, 0.95, 0.35)))
        guard case .sliderMoved(.right, _)? = engine.process(frame((1, 0.5, 0.5))).first else { return XCTFail() }
    }

    func testBottomSliderUsesHorizontalTravel() {
        var engine = started()
        _ = engine.process(frame((1, 0.5, 0.05)))
        _ = engine.process(frame((1, 0.55, 0.05)))
        guard case .sliderMoved(.bottom, let delta)? = engine.process(frame((1, 0.45, 0.05))).first else { return XCTFail() }
        XCTAssertEqual(delta, -0.1, accuracy: 1e-9)
    }

    func testCornerGoesToTheNearestEdge() {
        var engine = started()
        _ = engine.process(frame((1, 0.01, 0.12)))
        XCTAssertEqual(engine.process(frame((1, 0.01, 0.2))), [.sliderBegan(.left)])
        _ = engine.process(frame())
        _ = engine.process(frame((2, 0.11, 0.01)))
        XCTAssertEqual(engine.process(frame((2, 0.2, 0.01))), [.sliderBegan(.bottom)])
    }

    func testButtonFiresOnLift() {
        var engine = started()
        XCTAssertEqual(engine.process(frame((1, 0.6, 0.95))), [.buttonHighlighted(2)])
        XCTAssertEqual(engine.process(frame()), [.buttonHighlighted(nil), .buttonFired(2)])
    }

    func testSlidingOffAButtonCancelsIt() {
        var engine = started()
        _ = engine.process(frame((1, 0.6, 0.95)))
        XCTAssertEqual(engine.process(frame((1, 0.6, 0.5))), [.buttonHighlighted(nil)])
        XCTAssertEqual(engine.process(frame()), [])
    }

    func testEveryButtonIsReachable() {
        for count in 1...8 {
            for index in 0..<count {
                var engine = started(buttons: count)
                _ = engine.process(frame((1, (Double(index) + 0.5) / Double(count), 0.95)))
                XCTAssertTrue(engine.process(frame()).contains(.buttonFired(index)))
            }
        }
    }

    func testPadCornersStayInRange() {
        var engine = started(buttons: 8)
        XCTAssertEqual(engine.process(frame((1, 1.0, 1.0))), [.buttonHighlighted(7)])
        _ = engine.process(frame())
        XCTAssertEqual(engine.process(frame((2, 0.0, 1.0))), [.buttonHighlighted(0)])
    }

    func testReleasingTheKeyFiresNothing() {
        var engine = started()
        _ = engine.process(frame((1, 0.6, 0.95)))
        XCTAssertEqual(engine.end(), [.buttonHighlighted(nil)])
        XCTAssertEqual(engine.process(frame()), [])
    }

    func testFingersAlreadyDownAreIgnoredUntilLifted() {
        var engine = GestureEngine()
        _ = engine.process(frame((1, 0.05, 0.5)))
        engine.begin(edges: [.left], buttonCount: 4)
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.9))), [])
        XCTAssertEqual(engine.process(frame()), [])
        _ = engine.process(frame((1, 0.05, 0.5)))
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.6))), [.sliderBegan(.left)])
    }

    func testSecondFingerCancelsDrawing() {
        var engine = started()
        _ = engine.process(frame((1, 0.5, 0.5)))
        _ = engine.process(frame((1, 0.6, 0.5)))
        XCTAssertEqual(engine.process(frame((1, 0.6, 0.5), (2, 0.4, 0.5))), [.strokeCancelled])
        XCTAssertEqual(engine.process(frame()), [])
    }

    func testStrokeUsesRealProportions() {
        var engine = started()
        _ = engine.process(frame((1, 0.3, 0.5)))
        _ = engine.process(frame((1, 0.7, 0.5)))
        XCTAssertEqual(engine.process(frame()), [.strokeEnded([PadPoint(0.3 * 1.6, 0.5), PadPoint(0.7 * 1.6, 0.5)])])
    }

    func testShortTapIsNotAStroke() {
        var engine = started()
        _ = engine.process(frame((1, 0.5, 0.5)))
        XCTAssertEqual(engine.process(frame()), [.strokeCancelled])
    }

    func testUnusedZonesBelongToTheDrawPad() {
        var engine = started(edges: [], buttons: 0)
        _ = engine.process(frame((1, 0.02, 0.98)))
        guard case .strokeUpdated? = engine.process(frame((1, 0.5, 0.5))).first else { return XCTFail() }
    }

    func testOtherDevicesAreIgnoredDuringASession() {
        var engine = started()
        _ = engine.process(frame((1, 0.05, 0.5), device: 0))
        XCTAssertEqual(engine.process(frame((1, 0.6, 0.95), device: 1)), [])
        XCTAssertEqual(engine.process(frame((1, 0.05, 0.6), device: 0)), [.sliderBegan(.left)])
    }

    func testStepsDoNotDependOnFrameRate() {
        var slow = StepAccumulator(stepSize: 0.1), fast = StepAccumulator(stepSize: 0.1)
        XCTAssertEqual(slow.add(0.5), 5)
        XCTAssertEqual((0..<50).reduce(0) { total, _ in total + fast.add(0.01) }, 5)
        XCTAssertEqual(fast.add(-0.35), -3)
    }
}

/// Small repeatable random source, so a failure can be reproduced.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 31)
    }
}

final class ShapeTests: XCTestCase {
    private static let corners: [String: [PadPoint]] = [
        "right": [PadPoint(0, 0), PadPoint(1, 0)],
        "left": [PadPoint(1, 0), PadPoint(0, 0)],
        "up": [PadPoint(0, 0), PadPoint(0, 1)],
        "check": [PadPoint(0, 0.5), PadPoint(0.35, 0), PadPoint(1, 1)],
        "L": [PadPoint(0, 1), PadPoint(0, 0), PadPoint(0.7, 0)],
        "Z": [PadPoint(0, 1), PadPoint(1, 1), PadPoint(0, 0), PadPoint(1, 0)],
        "V": [PadPoint(0, 1), PadPoint(0.5, 0), PadPoint(1, 1)],
        "caret": [PadPoint(0, 0), PadPoint(0.5, 1), PadPoint(1, 0)],
        "circle": (0...40).map { PadPoint(cos(Double($0) / 40 * 2 * .pi), sin(Double($0) / 40 * 2 * .pi)) },
    ]

    /// A hand-like version: moved, resized, stretched, tilted and shaky.
    private func draw(_ name: String, _ random: inout SeededRandom) -> [PadPoint] {
        let scale = Double.random(in: 0.25...0.6, using: &random)
        let stretch = Double.random(in: 0.88...1.12, using: &random)
        let tilt = Double.random(in: -0.12...0.12, using: &random)
        let dx = Double.random(in: 0...0.5, using: &random), dy = Double.random(in: 0...0.3, using: &random)
        let points = Self.corners[name]!.map { p -> PadPoint in
            let x = (p.x + .random(in: -0.04...0.04, using: &random)) * stretch
            let y = p.y + .random(in: -0.04...0.04, using: &random)
            return PadPoint(x * cos(tilt) - y * sin(tilt), x * sin(tilt) + y * cos(tilt))
        }
        var result: [PadPoint] = []
        for (a, b) in zip(points, points.dropFirst()) {
            for step in 0..<12 {
                let t = Double(step) / 12
                result.append(PadPoint((a.x + t * (b.x - a.x)) * scale + dx + .random(in: -0.004...0.004, using: &random),
                                       (a.y + t * (b.y - a.y)) * scale + dy + .random(in: -0.004...0.004, using: &random)))
            }
        }
        result.append(PadPoint(points.last!.x * scale + dx, points.last!.y * scale + dy))
        return result
    }

    private func taught(_ random: inout SeededRandom, except: String? = nil) -> [ShapeGesture] {
        Self.corners.keys.sorted().filter { $0 != except }.map { name in
            ShapeGesture(name: name, samples: (0..<3).map { _ in draw(name, &random) }, action: .none)
        }
    }

    func testTaughtShapesAreRecognizedAndNeverConfused() {
        var random = SeededRandom(state: 7)
        var right = 0, wrong = 0, total = 0
        for _ in 0..<20 {
            let gestures = taught(&random)
            for name in Self.corners.keys.sorted() {
                for _ in 0..<10 {
                    total += 1
                    guard let match = ShapeRecognizer.recognize(draw(name, &random), in: gestures) else { continue }
                    if gestures.first(where: { $0.id == match.gestureID })!.name == name { right += 1 } else { wrong += 1 }
                }
            }
        }
        print("shapes: \(right) right, \(wrong) wrong, \(total - right - wrong) declined, of \(total)")
        XCTAssertEqual(wrong, 0)
        XCTAssertGreaterThan(Double(right) / Double(total), 0.95)
    }

    func testUntaughtShapesAreDeclined() {
        var random = SeededRandom(state: 11)
        var accepted = 0, total = 0
        for name in Self.corners.keys.sorted() {
            for _ in 0..<20 {
                let gestures = taught(&random, except: name)
                total += 1
                if ShapeRecognizer.recognize(draw(name, &random), in: gestures) != nil { accepted += 1 }
            }
        }
        print("untaught shapes accepted: \(accepted) of \(total)")
        XCTAssertLessThan(Double(accepted) / Double(total), 0.02)
    }

    func testDegenerateStrokesAreSafe() {
        var random = SeededRandom(state: 3)
        let gestures = taught(&random)
        XCTAssertNil(ShapeRecognizer.recognize([], in: gestures))
        XCTAssertNil(ShapeRecognizer.recognize([PadPoint(0, 0)], in: gestures))
        XCTAssertNil(ShapeRecognizer.recognize(Array(repeating: PadPoint(0.5, 0.5), count: 20), in: gestures))
        XCTAssertNil(ShapeRecognizer.recognize([PadPoint(0, 0), PadPoint(.nan, 1)], in: gestures))
    }

    func testTeachingNeedsThreeAlikeDrawings() {
        var random = SeededRandom(state: 5)
        var session = TeachingSession(existing: [])
        XCTAssertEqual(session.add(draw("Z", &random)), .accepted(remaining: 2))
        XCTAssertEqual(session.add(draw("up", &random)), .inconsistent)
        XCTAssertEqual(session.add(draw("Z", &random)), .accepted(remaining: 1))
        XCTAssertEqual(session.add(draw("Z", &random)), .finished)
        XCTAssertEqual(session.samples.count, 3)
    }

    func testTeachingRefusesALookalike() {
        var random = SeededRandom(state: 9)
        let known = ShapeGesture(name: "Zed", samples: (0..<3).map { _ in draw("Z", &random) }, action: .none)
        var session = TeachingSession(existing: [known])
        XCTAssertEqual(session.add(draw("Z", &random)), .tooSimilar(to: "Zed"))
        XCTAssertEqual(session.add(draw("circle", &random)), .accepted(remaining: 2))
    }
}

final class HoldKeyTests: XCTestCase {
    func testHoldOpensAndReleaseCloses() {
        var machine = HoldKeyMachine()
        XCTAssertEqual(machine.keyDown(), .startTimer)
        XCTAssertEqual(machine.timerFired(), .activate)
        XCTAssertEqual(machine.keyUp(), .deactivate)
    }

    func testOrdinaryShortcutNeverOpensThePad() {
        var machine = HoldKeyMachine()
        _ = machine.keyDown()
        XCTAssertNil(machine.interrupted())
        XCTAssertNil(machine.timerFired())
        XCTAssertNil(machine.keyUp())
        XCTAssertEqual(machine.keyDown(), .startTimer)
    }

    func testTypingClosesThePadUntilTheKeyIsReleased() {
        var machine = HoldKeyMachine()
        _ = machine.keyDown()
        _ = machine.timerFired()
        XCTAssertEqual(machine.interrupted(), .deactivate)
        XCTAssertNil(machine.keyDown())
        XCTAssertNil(machine.keyUp())
    }

    func testLateTimerAfterReleaseIsIgnored() {
        var machine = HoldKeyMachine()
        _ = machine.keyDown()
        _ = machine.keyUp()
        XCTAssertNil(machine.timerFired())
    }
}

final class LibraryTests: XCTestCase {
    func testKeyStrokeText() {
        XCTAssertEqual(KeyStroke("cmd+shift+z")?.text, "shift+cmd+z")
        XCTAssertEqual(KeyStroke("cmd+shift+z")?.symbols, "⇧⌘Z")
        XCTAssertNil(KeyStroke("cmd+"))
        XCTAssertNil(KeyStroke("hyper+a"))
        XCTAssertNil(KeyStroke("cmd+banana"))
    }

    func testTemplates() {
        XCTAssertEqual(Set(Templates.all.map(\.name)).count, Templates.all.count)
        for template in Templates.all {
            XCTAssertTrue((1...8).contains(template.makeLayout().buttons.count), template.name)
            XCTAssertNotEqual(template.makeLayout().id, template.makeLayout().id)
        }
    }

    func testPerAppLayoutAndFallback() {
        let a = PadLayout(name: "A"), b = PadLayout(name: "B")
        var library = PadLibrary(layouts: [a, b])
        library.appLayouts["com.example.app"] = b.id
        XCTAssertEqual(library.layout(forApp: "com.example.app").name, "B")
        XCTAssertEqual(library.layout(forApp: "com.other").name, "A")
        XCTAssertEqual(library.layout(forApp: nil).name, "A")
        library.removeLayout(b.id)
        XCTAssertEqual(library.appLayouts, [:])
        library.removeLayout(a.id)
        XCTAssertEqual(library.layouts.count, 1)
    }

    func testLayoutFileRoundTrip() throws {
        var layout = Templates.all[2].makeLayout()
        layout.gestures = [ShapeGesture(name: "Line", samples: [[PadPoint(0, 0), PadPoint(1, 0)]], action: .shortcut("Tidy"))]
        layout.left = SliderBinding(.keys(decrease: KeyStroke("left")!, increase: KeyStroke("right")!), sensitivity: 2, inverted: true)
        layout.buttons += [PadButton("App", .openApp("com.apple.Notes")), PadButton("None", .none)]
        let read = try LayoutFile.read(LayoutFile.export(layout))
        XCTAssertNotEqual(read.id, layout.id)
        XCTAssertEqual(read.name, layout.name)
        XCTAssertEqual(read.left, layout.left)
        XCTAssertEqual(read.buttons.map(\.action), layout.buttons.map(\.action))
        XCTAssertEqual(read.gestures[0].samples, layout.gestures[0].samples)
        XCTAssertEqual(read.actionsToReview, [.openApp("com.apple.Notes"), .shortcut("Tidy")])
    }

    func testBadLayoutFiles() throws {
        func error(_ text: String) -> LayoutFile.ImportError? {
            do { _ = try LayoutFile.read(Data(text.utf8)); return nil } catch { return error as? LayoutFile.ImportError }
        }
        XCTAssertEqual(error("hello"), .notALayout)
        XCTAssertEqual(error("{\"format\":\"other\",\"version\":1}"), .notALayout)
        XCTAssertEqual(error("{\"format\":\"padlayout\",\"version\":99}"), .newerVersion)
        XCTAssertEqual(error("{\"format\":\"padlayout\",\"version\":1}"), .notALayout)
        XCTAssertThrowsError(try LayoutFile.read(Data(count: 6_000_000)))
    }

    func testImportTrimsExtraButtonsAndClampsSensitivity() throws {
        let layout = PadLayout(name: "Big", left: SliderBinding(.volume, sensitivity: 900),
                               buttons: (0..<20).map { PadButton("\($0)", .none) })
        let read = try LayoutFile.read(LayoutFile.export(layout))
        XCTAssertEqual(read.buttons.count, 8)
        XCTAssertEqual(read.left?.sensitivity, 4)
    }

    func testStoreSavesAndSetsDamagedFilesAside() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(url: folder.appendingPathComponent("library.json"))
        var library = PadLibrary()
        library.holdKey = .function
        try store.save(library)
        XCTAssertEqual(store.load(), library)
        try Data("broken".utf8).write(to: store.url)
        XCTAssertEqual(store.load().holdKey, .rightCommand)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(files.filter { $0.contains("damaged") }.count, 1)
    }

    func testRawTouchLayoutMatchesTheFramework() {
        XCTAssertEqual(MemoryLayout<PadRawTouch>.size, 96)
    }
}
