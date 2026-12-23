import XCTest
@testable import LatchCore

final class GeometryTests: XCTestCase {
    func testSimilarityRecoversKnownTransform() throws {
        let points = [Vec2(0, 0), Vec2(10, 0), Vec2(4, 9)]
        let moved = points.map { Vec2(2 * (-$0.y) + 5, 2 * $0.x - 3) } // 90 degrees, twice the size
        let t = try XCTUnwrap(SimilarityTransform(from: points, to: moved))
        for (p, q) in zip(points, moved) {
            XCTAssertEqual((t.apply(p) - q).length, 0, accuracy: 1e-9)
            XCTAssertEqual((t.applyInverse(q) - p).length, 0, accuracy: 1e-9)
        }
        XCTAssertNil(SimilarityTransform(from: [Vec2(1, 1), Vec2(1, 1)], to: [Vec2(0, 0), Vec2(1, 0)]))
    }

    func testChannelOrderAndBlackOutside() throws {
        // Solid colour: blue 10, green 20, red 30.
        let bytes = [UInt8]((0..<200 * 200).flatMap { _ in [10, 20, 30, 255] as [UInt8] })
        let image = try XCTUnwrap(PixelImage(width: 200, height: 200, bytesPerRow: 800, bytes: bytes))
        let patch = try XCTUnwrap(image.livenessPatch(Box(x: 80, y: 80, width: 40, height: 50), scale: 2.7))
        XCTAssertEqual([patch[0], patch[6400], patch[12800]], [10, 20, 30])
        XCTAssertEqual(patch.count, 3 * 80 * 80)

        let centred = FaceLandmarks(leftEye: Vec2(80, 90), rightEye: Vec2(120, 90), nose: Vec2(100, 110),
                                    leftMouth: Vec2(85, 130), rightMouth: Vec2(115, 130), eyeOpenness: 0.3)
        let face = try XCTUnwrap(image.alignedFace(centred))
        let middle = 56 * 112 + 56
        XCTAssertEqual([face[middle], face[middle + 12544], face[middle + 25088]].map { $0.rounded() }, [30, 20, 10])

        var corner = centred
        corner.leftEye = Vec2(-20, 10); corner.rightEye = Vec2(20, 10); corner.nose = Vec2(0, 30)
        corner.leftMouth = Vec2(-15, 50); corner.rightMouth = Vec2(15, 50)
        XCTAssertEqual(try XCTUnwrap(image.alignedFace(corner))[0], 0)
    }

    func testBadImageSizesAreRefused() {
        XCTAssertNil(PixelImage(width: 10, height: 10, bytesPerRow: 40, bytes: [UInt8](repeating: 0, count: 399)))
        XCTAssertNil(PixelImage(width: 10, height: 10, bytesPerRow: 39, bytes: [UInt8](repeating: 0, count: 400)))
    }
}

final class MatcherTests: XCTestCase {
    func testScoreNeedsTwoCloseSamples() {
        let face = SavedFace(name: "Me", samples: [[1, 0, 0], [0, 1, 0], [0, 0, 1]])
        XCTAssertEqual(FaceMatcher.score([5, 0, 0], against: face), 0.5, accuracy: 1e-6)
        XCTAssertEqual(FaceMatcher.score([1, 0, 0], against: SavedFace(name: "One", samples: [[1, 0, 0]])), -1)
    }
    func testBrokenVectorsNeverMatch() {
        let face = SavedFace(name: "Me", samples: [[1, 0], [1, 0]])
        XCTAssertEqual(FaceMatcher.score([0, 0], against: face), -1)
        XCTAssertEqual(FaceMatcher.score([.nan, 1], against: face), -1)
        XCTAssertEqual(FaceMatcher.score([1, 0, 0], against: face), -1)
        XCTAssertEqual(FaceMatcher.best([1, 0], in: []).score, -1)
    }
}

final class ScanTests: XCTestCase {
    /// Runs a five-second scan at 15 frames a second.
    private func run(_ strictness: Strictness, seconds: Double = 5, similarity: Float = 0.8, realness: Double? = 0.97,
                     device: Bool = false, landmarks: (Double, inout SeededRandom) -> FaceLandmarks) -> ScanSession.Verdict {
        var rng = SeededRandom(7), session = ScanSession(strictness: strictness)
        var verdict = session.verdict
        for i in 0..<Int(seconds * 15) {
            let t = Double(i) / 15
            verdict = session.add(FaceObservation(time: t, landmarks: landmarks(t, &rng), similarity: similarity,
                                                  realness: realness, insideDeviceShape: device))
            if verdict == .accepted { break }
        }
        return verdict
    }
    private func blinking(_ t: Double) -> Double { (1.0..<1.15).contains(t) ? 0.08 : 0.3 }
    private func turning(_ t: Double) -> Double { 0.25 * sin(t * 2) }

    func testStillPictureNeedsMoreThanAMatch() {
        let still: (Double, inout SeededRandom) -> FaceLandmarks = { _, r in Synthetic.landmarks(noise: 1.5, using: &r) }
        XCTAssertEqual(run(.standard, landmarks: still), .keepLooking(.movement))
        XCTAssertEqual(run(.strict, landmarks: still), .keepLooking(.movement))
        XCTAssertEqual(run(.relaxed, landmarks: still), .accepted)
    }

    func testWavingAFlatPhotoIsNotATurn() {
        for angle in [0.2, 0.4, 0.6] {
            XCTAssertEqual(run(.standard) { t, r in
                Synthetic.landmarks(yaw: angle * sin(t * 2), pitch: 0.2 * cos(t), roll: 0.2 * sin(t),
                                    flat: true, shift: Vec2(60 * sin(t), 20 * cos(t)), noise: 1, using: &r)
            }, .keepLooking(.movement), "photo swung by \(angle) rad")
        }
    }

    func testBlinkOrTurnPassesStandardAndStrictNeedsBoth() {
        let blink: (Double, inout SeededRandom) -> FaceLandmarks = { t, r in
            Synthetic.landmarks(open: self.blinking(t), noise: 1, using: &r) }
        let turn: (Double, inout SeededRandom) -> FaceLandmarks = { t, r in
            Synthetic.landmarks(yaw: self.turning(t), noise: 1, using: &r) }
        XCTAssertEqual(run(.standard, landmarks: blink), .accepted)
        XCTAssertEqual(run(.standard, landmarks: turn), .accepted)
        XCTAssertEqual(run(.strict, landmarks: blink), .keepLooking(.movement))
        XCTAssertEqual(run(.strict, landmarks: turn), .keepLooking(.movement))
        XCTAssertEqual(run(.strict) { t, r in
            Synthetic.landmarks(yaw: self.turning(t), open: self.blinking(t), noise: 1, using: &r)
        }, .accepted)
    }

    func testEachCheckCanRefuseOnItsOwn() {
        let live: (Double, inout SeededRandom) -> FaceLandmarks = { t, r in
            Synthetic.landmarks(yaw: self.turning(t), open: self.blinking(t), using: &r) }
        for s in Strictness.allCases {
            XCTAssertEqual(run(s, landmarks: live), .accepted)
            XCTAssertEqual(run(s, similarity: s.minimumSimilarity - 0.01, landmarks: live), .keepLooking(.match))
            XCTAssertEqual(run(s, realness: 0.3, landmarks: live), .keepLooking(.realness))
            XCTAssertEqual(run(s, realness: nil, landmarks: live), .keepLooking(.realness))
            XCTAssertEqual(run(s, device: true, landmarks: live), .keepLooking(.deviceShape))
        }
    }

    func testProofDoesNotCarryOverToAnotherFace() {
        var rng = SeededRandom(1), session = ScanSession(strictness: .standard)
        func add(_ t: Double, _ similarity: Float, open: Double, x: Double) -> ScanSession.Verdict {
            session.add(FaceObservation(time: t, landmarks: Synthetic.landmarks(open: open, shift: Vec2(x, 0), using: &rng),
                                        similarity: similarity, realness: 0.99, insideDeviceShape: false))
        }
        for i in 0..<30 { XCTAssertNotEqual(add(Double(i) / 15, 0.1, open: blinking(Double(i) / 15), x: 0), .accepted) }
        // The owner's still photo appears elsewhere in the frame.
        for i in 30..<90 { XCTAssertEqual(add(Double(i) / 15, 0.9, open: 0.3, x: 400) == .accepted, false) }
        // The same thing in the same place, after a short gap.
        for i in 0..<60 { XCTAssertNotEqual(add(7 + Double(i) / 15, 0.9, open: 0.3, x: 400), .accepted) }
    }

    func testStrangerWithAFewLuckyFramesIsRefused() {
        var n = 0
        var rng = SeededRandom(3), session = ScanSession(strictness: .relaxed)
        for i in 0..<75 {
            n += 1
            let v = session.add(FaceObservation(time: Double(i) / 15, landmarks: Synthetic.landmarks(using: &rng),
                                                similarity: n % 3 == 0 ? 0.6 : 0.2, realness: 1, insideDeviceShape: false))
            XCTAssertNotEqual(v, .accepted)
        }
        XCTAssertTrue(session.sawFace)
    }

    func testASleepingOwnerIsRefusedEvenWhenTheMacIsMovedAround() {
        for strictness in Strictness.allCases {
            var rng = SeededRandom(9), session = ScanSession(strictness: strictness)
            for i in 0..<75 {
                let t = Double(i) / 15
                let face = Synthetic.landmarks(yaw: turning(t), open: 0.1, noise: 1, using: &rng)
                XCTAssertNotEqual(session.add(FaceObservation(time: t, landmarks: face, similarity: 0.9, realness: 1,
                                                              insideDeviceShape: false, usualEyeOpenness: 0.3)), .accepted)
            }
            XCTAssertEqual(session.verdict, .keepLooking(.eyesOpen))
        }
    }

    func testTinyFacesAreIgnored() {
        var rng = SeededRandom(3), session = ScanSession(strictness: .relaxed)
        let far = Synthetic.landmarks(distance: 3000, using: &rng)
        _ = session.add(FaceObservation(time: 0, landmarks: far, similarity: 1, realness: 1, insideDeviceShape: false))
        XCTAssertFalse(session.sawFace)
    }
}

final class EnrolmentTests: XCTestCase {
    func testWalksThroughAllPoses() {
        var rng = SeededRandom(5), guide = EnrolmentGuide(), t = 0.0, got: [EnrolmentGuide.Pose] = []
        let poses: [(Double, Double)] = [(0, 0), (0.28, 0), (0, 0), (-0.28, 0), (0, 0.28), (0, 0), (0, -0.28)]
        for (yaw, pitch) in poses {
            for _ in 0..<15 {
                t += 1.0 / 15
                if let p = guide.add(Synthetic.landmarks(yaw: yaw, pitch: pitch, noise: 0.5, using: &rng), time: t) { got.append(p) }
            }
        }
        XCTAssertEqual(got, EnrolmentGuide.Pose.allCases)
        XCTAssertNil(guide.current)
        XCTAssertEqual(guide.progress, 1)
    }
    func testHoldingStillDoesNotFinish() {
        var rng = SeededRandom(5), guide = EnrolmentGuide()
        for i in 0..<100 { _ = guide.add(Synthetic.landmarks(noise: 0.5, using: &rng), time: Double(i) / 15) }
        XCTAssertEqual(guide.current, .oneSide)
    }
}

final class PolicyTests: XCTestCase {
    private func ready(rejected: Int = 0) -> UnlockPolicy {
        var p = UnlockPolicy(rejectedPasswords: rejected)
        p.isArmed = true
        return p
    }

    func testNormalUnlock() {
        var p = ready()
        XCTAssertEqual(p.handle(.screenLocked), [], "locking by hand must not unlock again at once")
        XCTAssertNil(p.obstacle)
        XCTAssertEqual(p.handle(.woke), [.startScan])
        XCTAssertEqual(p.obstacle, .busy)
        XCTAssertEqual(p.handle(.spacePressed), [], "already scanning")
        XCTAssertEqual(p.handle(.scanMatched), [.typePassword])
        XCTAssertEqual(p.handle(.screenUnlocked), [])
        XCTAssertEqual(p.rejectedPasswords, 0)
    }

    func testNothingHappensUnlessLockedArmedAndActive() {
        var p = ready()
        XCTAssertEqual(p.handle(.woke), [])
        XCTAssertEqual(p.handle(.scanMatched), [])
        _ = p.handle(.screenLocked)
        p.isArmed = false
        XCTAssertEqual(p.handle(.woke), [])
        p.isArmed = true; p.isPaused = true
        XCTAssertEqual(p.handle(.spacePressed), [])
        p.isPaused = false; p.scanOnWake = false
        XCTAssertEqual(p.handle(.woke), [])
        XCTAssertEqual(p.handle(.spacePressed), [.startScan])
    }

    func testMatchAfterUnlockTypesNothing() {
        var p = ready()
        _ = p.handle(.screenLocked); _ = p.handle(.woke)
        XCTAssertEqual(p.handle(.screenUnlocked), [.stopScan])
        XCTAssertEqual(p.handle(.scanMatched), [])
    }

    func testStopsAfterTwoRejectedPasswords() {
        var p = ready()
        _ = p.handle(.screenLocked)
        _ = p.handle(.woke); _ = p.handle(.scanMatched)
        XCTAssertEqual(p.handle(.stillLockedAfterTyping), [])
        _ = p.handle(.spacePressed); _ = p.handle(.scanMatched)
        XCTAssertEqual(p.handle(.stillLockedAfterTyping), [.askForNewPassword])
        XCTAssertEqual(p.handle(.spacePressed), [])
        // Unlocking by hand doesn't bring the old password back, and neither does a relaunch.
        _ = p.handle(.screenUnlocked); _ = p.handle(.screenLocked)
        XCTAssertEqual(p.handle(.woke), [])
        var relaunched = ready(rejected: p.rejectedPasswords)
        _ = relaunched.handle(.screenLocked)
        XCTAssertEqual(relaunched.handle(.woke), [])
        _ = relaunched.handle(.passwordReplaced)
        XCTAssertEqual(relaunched.handle(.woke), [.startScan])
    }

    func testStandsDownAfterFiveUnknownFacesUntilNextUnlock() {
        var p = ready()
        _ = p.handle(.screenLocked)
        for _ in 0..<20 { XCTAssertEqual(p.handle(.spacePressed), [.startScan]); _ = p.handle(.scanFailed(sawFace: false)) }
        for _ in 0..<5 { XCTAssertEqual(p.handle(.spacePressed), [.startScan]); _ = p.handle(.scanFailed(sawFace: true)) }
        XCTAssertEqual(p.handle(.spacePressed), [])
        _ = p.handle(.screenLocked)
        XCTAssertEqual(p.handle(.spacePressed), [], "a repeated lock event must not reset the count")
        _ = p.handle(.screenUnlocked); _ = p.handle(.screenLocked)
        XCTAssertEqual(p.handle(.spacePressed), [.startScan])
    }

    func testAbortedTypingIsNotARejectedPassword() {
        var p = ready()
        _ = p.handle(.screenLocked); _ = p.handle(.woke); _ = p.handle(.scanMatched)
        _ = p.handle(.typingAborted)
        XCTAssertEqual(p.rejectedPasswords, 0)
        XCTAssertEqual(p.handle(.spacePressed), [.startScan])
    }
}

final class PresenceTests: XCTestCase {
    /// Looks five times a second. Returns the times at which a scan would start.
    private func starts(away: Bool = false, stay: Double? = nil, faceDuring spans: [ClosedRange<Double>], until end: Double = 20) -> [Double] {
        var gate = PresenceGate(alreadyAway: away, stayTime: stay), out: [Double] = []
        for i in 0..<Int(end * 5) {
            let t = Double(i) / 5
            if gate.update(faceVisible: spans.contains { $0.contains(t) }, time: t) { out.append(t) }
        }
        return out
    }
    func testStayingAfterLockingNeverUnlocks() {
        XCTAssertEqual(starts(faceDuring: [0...20]), [])
        XCTAssertEqual(starts(faceDuring: [0...4, 5...9, 10...20]), [], "short looks away don't count as leaving")
    }
    func testComingBackStartsOneScan() {
        XCTAssertEqual(starts(faceDuring: [0...3, 8...20]), [8])
        XCTAssertEqual(starts(faceDuring: [5...8, 12...20]), [5, 12])
    }
    func testStayingCountsAfterAWhileWhenAllowed() {
        XCTAssertEqual(starts(stay: 5, faceDuring: [0...20], until: 9), [5])
        XCTAssertEqual(starts(stay: 5, faceDuring: [0...4.5]), [], "walking away in time keeps it locked")
        XCTAssertEqual(starts(stay: 5, faceDuring: [0...1, 3.4...4]), [3.4], "coming back still counts at once")
        XCTAssertEqual(starts(away: true, stay: 5, faceDuring: [0...20], until: 4), [0])
    }
    func testWakingTheDisplayCountsAsArriving() {
        XCTAssertEqual(starts(away: true, faceDuring: [0...20]), [0])
    }
    func testWatchFollowsTheRules() {
        var p = UnlockPolicy()
        XCTAssertFalse(p.shouldWatch)
        p.isArmed = true
        _ = p.handle(.screenLocked)
        XCTAssertTrue(p.shouldWatch)
        for _ in 0..<5 {
            XCTAssertEqual(p.handle(.faceAppeared), [.startScan])
            XCTAssertFalse(p.shouldWatch)
            _ = p.handle(.scanFailed(sawFace: true))
        }
        XCTAssertFalse(p.shouldWatch, "the camera goes off after five refused faces")
        _ = p.handle(.screenUnlocked)
        XCTAssertFalse(p.shouldWatch)
    }
}

final class LoneKeyTests: XCTestCase {
    /// Checks the counter every 80 ms and returns how often a lone key was reported.
    private func reports(pressesAt times: [Double], until end: Double = 5) -> Int {
        var detector = LoneKeyDetector(count: 100), fired = 0
        for i in 0..<Int(end / 0.08) {
            let t = Double(i) * 0.08
            if detector.update(count: 100 + UInt32(times.filter { $0 <= t }.count), time: t) { fired += 1 }
        }
        return fired
    }
    func testOnlyTheFirstPressAfterAQuietMomentCounts() {
        XCTAssertEqual(reports(pressesAt: []), 0)
        XCTAssertEqual(reports(pressesAt: [1]), 1)
        XCTAssertEqual(reports(pressesAt: [1, 3]), 2)
        XCTAssertEqual(reports(pressesAt: [1, 1.2, 1.4, 1.7, 2.0, 2.4]), 1)
    }
}

final class TypingTests: XCTestCase {
    func testKeystrokesKeepCharactersWhole() {
        XCTAssertEqual(Typing.keystrokes(for: "aé👩‍👧").count, 3)
        XCTAssertEqual(Typing.keystrokes(for: "pä$$ w0rd").flatMap { $0 }, Array("pä$$ w0rd".utf16))
        XCTAssertEqual(Typing.deletesNeeded(keyPresses: 1), 2)
        XCTAssertEqual(Typing.deletesNeeded(keyPresses: 900), 64)
    }
}

final class ScanArtTests: XCTestCase {
    /// The furthest any point moves when two pictures have the same lines, or nil.
    private func distance(_ a: ScanArt, _ b: ScanArt) -> Double? {
        guard a.lines.map(\.points.count) == b.lines.map(\.points.count) else { return nil }
        return zip(a.lines, b.lines).flatMap { zip($0.points, $1.points) }.map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max()
    }
    func testStartsAsAFaceAndEndsAsATickInACircle() throws {
        XCTAssertEqual(ScanArt.at(.scanning, time: 0.1).lines.count, 4, "outline, two eyes and a mouth")
        XCTAssertEqual(ScanArt.at(.scanning, time: 1).lines.count, 8, "and four arcs")
        for calm in [false, true] {
            let done = ScanArt.at(.success(after: 1), time: 1.2, calm: calm)
            XCTAssertEqual(done.lines.count, 2)
            XCTAssertEqual(try XCTUnwrap(done.lines[0].points.map(\.x).max()), 1, accuracy: 0.01)
            XCTAssertEqual(done.lines[1].points.count, 3)
            XCTAssertEqual(done.success, 1)
        }
        let no = ScanArt.at(.failure(after: 1), time: 1)
        XCTAssertEqual(no.lines.count, 4)
        XCTAssertEqual(no.failure, 1)
    }
    func testPhaseChangesDoNotJump() {
        for calm in [false, true] {
            for before in stride(from: 0.0, to: 7, by: 0.1) {
                let last = ScanArt.at(.scanning, time: before, calm: calm)
                XCTAssertEqual(ScanArt.at(.success(after: before), time: 0, calm: calm), last)
                XCTAssertEqual(ScanArt.at(.failure(after: before), time: 0, calm: calm), last)
            }
        }
    }
    func testScanningNeverJumpsBetweenFrames() throws {
        for i in 45..<900 {
            let a = ScanArt.at(.scanning, time: Double(i) / 120), b = ScanArt.at(.scanning, time: Double(i + 1) / 120)
            XCTAssertLessThan(try XCTUnwrap(distance(a, b)), 0.06, "at \(Double(i) / 120)")
            XCTAssertLessThan(zip(a.lines, b.lines).map { abs($0.light - $1.light) }.max()!, 0.2)
        }
    }
    func testEverythingStaysInsideItsFrame() {
        for phase in [ScanArt.Phase.scanning, .success(after: 1.7), .failure(after: 1.7)] {
            for t in stride(from: 0.0, to: 4, by: 0.02) {
                let art = ScanArt.at(phase, time: t)
                let far = art.lines.flatMap { l in l.points.map { ($0.x * $0.x + $0.y * $0.y).squareRoot() + l.width / 2 } }.max()!
                XCTAssertLessThan(far * art.scale + abs(art.shift), ScanArt.extent)
                XCTAssertTrue(art.lines.allSatisfy { $0.opacity >= 0 && $0.opacity <= 1 })
            }
        }
    }
}

final class MotionTests: XCTestCase {
    func testSpringArrivesAndSpeedMatchesTheMove() {
        for damping in [0.5, 0.8, 1.0] {
            let s = Spring(response: 0.4, damping: damping)
            XCTAssertEqual(s.state(from: 3, speed: 5, to: 7, after: 3).value, 7, accuracy: 1e-4)
            for t in [0.05, 0.2, 0.4] {
                let a = s.state(from: 3, speed: 5, to: 7, after: t), b = s.state(from: 3, speed: 5, to: 7, after: t + 1e-6)
                XCTAssertEqual((b.value - a.value) / 1e-6, a.speed, accuracy: 1e-2)
            }
        }
    }
    func testClosingHalfWayOpenKeepsPlaceAndSpeed() {
        let notch = Vec2(200, 37), open = Vec2(236, 199)
        var island = Island()
        island.open(at: 10)
        XCTAssertEqual(island.frame(at: 10, notch: notch, open: open).height, 37)
        let opening = island
        island.close(at: 10.15)
        let before = opening.frame(at: 10.15, notch: notch, open: open), after = island.frame(at: 10.15, notch: notch, open: open)
        XCTAssertEqual(before.height, after.height, accuracy: 1e-9)
        XCTAssertGreaterThan(island.frame(at: 10.16, notch: notch, open: open).height, after.height, "it still has its speed")
        XCTAssertEqual(island.frame(at: 10.15 + Island.closingTime, notch: notch, open: open).height, 37, accuracy: 3)
    }
    func testOpeningOvershootsOnlyWhenAllowed() {
        for calm in [false, true] {
            var island = Island(calm: calm)
            island.open(at: 0)
            let tallest = stride(from: 0.0, to: 2, by: 0.01).map { island.frame(at: $0, notch: Vec2(120, 2), open: Vec2(236, 164)).height }.max()!
            if calm { XCTAssertLessThanOrEqual(tallest, 164.001) } else { XCTAssertGreaterThan(tallest, 168) }
        }
    }
    func testOutlineIsSymmetricAndFits() {
        var island = Island()
        island.open(at: 0)
        for t in stride(from: 0.0, to: 1.5, by: 0.05) {
            let f = island.frame(at: t, notch: Vec2(120, 2), open: Vec2(236, 164)), edge = Island.outline(f)
            for (a, b) in zip(edge, edge.reversed()) { XCTAssertEqual(a.x, -b.x, accuracy: 1e-9); XCTAssertEqual(a.y, b.y, accuracy: 1e-9) }
            XCTAssertEqual(edge.map(\.y).max()!, f.height, accuracy: 1e-6)
            XCTAssertGreaterThanOrEqual(edge.map(\.y).min()!, -1e-9)
        }
    }
}

#if canImport(CryptoKit)
import CryptoKit

final class VaultTests: XCTestCase {
    private let contents = VaultContents(password: "corr€ct horse", faces: [SavedFace(name: "Me", samples: [[1, 0], [0, 1]])])

    func testRoundTripAndWrongKey() throws {
        let key = P256.KeyAgreement.PrivateKey(), other = P256.KeyAgreement.PrivateKey()
        let sealed = try SealedVault.seal(contents, to: key.publicKey)
        let stored = try JSONEncoder().encode(sealed)
        XCTAssertNil(String(decoding: stored, as: UTF8.self).range(of: "horse"))
        let loaded = try JSONDecoder().decode(SealedVault.self, from: stored)
        XCTAssertEqual(try loaded.open(recipient: key.publicKey) { try key.sharedSecretFromKeyAgreement(with: $0) }, contents)
        XCTAssertThrowsError(try loaded.open(recipient: other.publicKey) { try other.sharedSecretFromKeyAgreement(with: $0) })
    }

    func testEverySealIsDifferentAndTamperingIsCaught() throws {
        let key = P256.KeyAgreement.PrivateKey()
        let a = try SealedVault.seal(contents, to: key.publicKey), b = try SealedVault.seal(contents, to: key.publicKey)
        XCTAssertNotEqual(a.box, b.box)
        var box = a.box
        box[box.count / 2] ^= 1
        let bad = SealedVault(version: a.version, oneTimeKey: a.oneTimeKey, box: box)
        XCTAssertThrowsError(try bad.open(recipient: key.publicKey) { try key.sharedSecretFromKeyAgreement(with: $0) })
    }
}
#endif
