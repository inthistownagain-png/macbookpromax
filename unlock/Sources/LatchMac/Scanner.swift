import CoreVideo
import Foundation
import LatchCore

/// Runs the camera and the analyzer together. Callbacks arrive on the main actor.
@MainActor
final class Scanner {
    enum Outcome: Equatable {
        case accepted
        case refused(ScanSession.Missing, sawFace: Bool)
        case failed(String)
    }
    struct Live: Sendable {
        var similarity: Float
        var realness: Double?
        var missing: ScanSession.Missing?
        /// Seconds from asking for the camera to its first picture.
        var cameraDelay: Double
    }

    let camera = Camera()
    private let models: URL
    private let work = Work()
    private var token = 0

    init(models: URL) { self.models = models }

    /// Loads the models ahead of time so the first scan is quick.
    func warmUp() async throws {
        let models = models, work = work
        try await Task.detached(priority: .utility) { try work.load(models) }.value
    }

    /// Looks for a saved face for up to `seconds`, counted from the first camera frame.
    /// With `keepGoing`, it reports live values and doesn't stop at the first match.
    func scan(faces: [SavedFace], strictness: Strictness, seconds: Double, keepGoing: Bool = false,
              live: @escaping @MainActor (Live) -> Void = { _ in },
              finished: @escaping @MainActor (Outcome) -> Void) {
        let work = work
        let mine = begin(frame: { pixels, time, report in
            // This runs on the camera queue.
            let outcome: Outcome?
            do { outcome = try work.step(pixels, time, faces, strictness, seconds, keepGoing) }
            catch { outcome = .failed(error.localizedDescription) }
            let now = work.live
            report { scanner in
                if let now { live(now) }
                if let outcome { scanner.stop(); finished(outcome) }
            }
        }, failed: { finished(.failed($0)) })
        // Safety net if the camera starts but never sends a frame.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds + 6))
            guard let self, self.token == mine else { return }
            self.stop()
            finished(.failed("The camera sent no picture."))
        }
    }

    /// Passes every analyzed frame on, for enrolment.
    func watch(_ onFrame: @escaping @MainActor (FaceAnalyzer.Result?, Double) -> Void,
               failed: @escaping @MainActor (String) -> Void) {
        let work = work
        begin(frame: { pixels, time, report in
            do {
                let result = try work.analyze(pixels)
                report { _ in onFrame(result, time) }
            } catch {
                let message = error.localizedDescription
                report { $0.stop(); failed(message) }
            }
        }, failed: failed)
    }

    /// Keeps the camera on and reports once when someone arrives. See `PresenceGate`.
    func waitForSomeone(alreadyAway: Bool, stayTime: Double?, arrived: @escaping @MainActor () -> Void,
                        failed: @escaping @MainActor (String) -> Void) {
        let work = work
        begin(frame: { pixels, time, report in
            if work.someoneArrived(pixels, time, alreadyAway, stayTime) { report { _ in arrived() } }
        }, failed: failed)
    }

    func stop() {
        token += 1
        camera.stop()
    }

    private typealias Report = @Sendable (@escaping @MainActor @Sendable (Scanner) -> Void) -> Void

    /// Starts the camera and returns a token that is valid until the scan is stopped.
    @discardableResult
    private func begin(frame: @escaping @Sendable (CVPixelBuffer, Double, Report) -> Void,
                       failed: @escaping @MainActor (String) -> Void) -> Int {
        token += 1
        let mine = token, models = models, work = work, asked = Date()
        // Results of a scan that was stopped meanwhile are dropped.
        let report: Report = { [weak self] action in
            Task { @MainActor in
                guard let self, self.token == mine else { return }
                action(self)
            }
        }
        camera.start({ pixels, time in
            do {
                if try work.prepare(for: mine, models, asked) { frame(pixels, time, report) }
            } catch {
                let message = error.localizedDescription
                report { $0.stop(); failed(message) }
            }
        }, failed: { error in
            let message = error.localizedDescription
            report { $0.stop(); failed(message) }
        })
        return mine
    }

    /// State owned by the camera queue. `load` is also called while warming up, so it locks.
    private final class Work: @unchecked Sendable {
        private let lock = NSLock()
        private var analyzer: FaceAnalyzer?
        private var session: ScanSession?
        private var firstFrame: Double?
        private var current = 0
        private var usable = false
        private var gate: PresenceGate?
        private var lastLook = 0.0
        private var cameraDelay = 0.0
        private(set) var live: Live?

        func load(_ folder: URL) throws {
            lock.lock(); defer { lock.unlock() }
            if analyzer == nil { analyzer = try FaceAnalyzer(models: folder) }
        }

        /// Clears the previous scan and loads the models. False once this scan has ended in an error.
        func prepare(for scan: Int, _ folder: URL, _ asked: Date) throws -> Bool {
            if current != scan {
                current = scan
                cameraDelay = Date().timeIntervalSince(asked)
                session = nil; firstFrame = nil; live = nil
                gate = nil; lastLook = 0
                usable = false
                try load(folder)
                usable = true
            }
            return usable
        }

        func analyze(_ pixels: CVPixelBuffer) throws -> FaceAnalyzer.Result? { try analyzer?.analyze(pixels) }

        func someoneArrived(_ pixels: CVPixelBuffer, _ time: Double, _ alreadyAway: Bool, _ stayTime: Double?) -> Bool {
            // Five looks a second are enough and keep the Mac cool.
            guard time - lastLook >= 0.2 else { return false }
            lastLook = time
            var gate = self.gate ?? PresenceGate(alreadyAway: alreadyAway, stayTime: stayTime)
            defer { self.gate = gate }
            return gate.update(faceVisible: FaceAnalyzer.seesFace(pixels), time: time)
        }

        func step(_ pixels: CVPixelBuffer, _ time: Double, _ faces: [SavedFace], _ strictness: Strictness,
                  _ seconds: Double, _ keepGoing: Bool) throws -> Outcome? {
            var session = self.session ?? ScanSession(strictness: strictness)
            let start = firstFrame ?? time
            firstFrame = start
            var verdict = session.verdict
            live = nil
            if let r = try analyze(pixels) {
                let (similarity, face) = FaceMatcher.best(r.embedding, in: faces)
                verdict = session.add(FaceObservation(time: time, landmarks: r.landmarks, similarity: similarity,
                                                      realness: r.realness, insideDeviceShape: r.insideDeviceShape,
                                                      usualEyeOpenness: face?.eyeOpenness ?? 0))
                var missing: ScanSession.Missing?
                if case .keepLooking(let m) = verdict { missing = m }
                live = Live(similarity: similarity, realness: r.realness, missing: missing, cameraDelay: cameraDelay)
                self.session = session
                if verdict == .accepted, !keepGoing { return .accepted }
            }
            guard time - start >= seconds else { return nil }
            if case .keepLooking(let missing) = verdict { return .refused(missing, sawFace: session.sawFace) }
            return .accepted
        }
    }
}
