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
              live: ((Live) -> Void)? = nil, finished: @escaping (Outcome) -> Void) {
        begin { [work] pixels, time, report in
            // Everything here runs on the camera queue.
            let outcome: Outcome?
            do { outcome = try work.step(pixels, time, faces, strictness, seconds, keepGoing) }
            catch { outcome = .failed(error.localizedDescription) }
            let now = work.live
            report { scanner in
                if let now { live?(now) }
                if let outcome { scanner.stop(); finished(outcome) }
            }
        } failed: { finished(.failed($0)) }
        // Safety net if the camera starts but never sends a frame.
        let mine = token
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 6) { [weak self] in
            guard let self, self.token == mine else { return }
            self.stop()
            finished(.failed("The camera sent no picture."))
        }
    }

    /// Passes every analyzed frame on, for enrolment.
    func watch(_ onFrame: @escaping (FaceAnalyzer.Result?, Double) -> Void, failed: @escaping (String) -> Void) {
        begin { [work] pixels, time, report in
            let result = Swift.Result { try work.analyze(pixels) }
            report { scanner in
                switch result {
                case .success(let r): onFrame(r, time)
                case .failure(let e): scanner.stop(); failed(e.localizedDescription)
                }
            }
        } failed: { failed($0) }
    }

    func stop() {
        token += 1
        camera.stop()
    }

    private typealias Report = (@escaping @MainActor (Scanner) -> Void) -> Void

    private func begin(_ frame: @escaping (CVPixelBuffer, Double, @escaping Report) -> Void,
                       failed: @escaping (String) -> Void) {
        token += 1
        let mine = token, models = models, work = work
        // Results of a scan that was stopped meanwhile are dropped.
        let report: Report = { [weak self] action in
            nonisolated(unsafe) let action = action
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.token == mine else { return }
                    action(self)
                }
            }
        }
        nonisolated(unsafe) let failed = failed
        nonisolated(unsafe) let reportFailure = report
        var ready = false
        camera.start({ pixels, time in
            if !ready {
                ready = true
                work.reset()
                do { try work.load(models) }
                catch {
                    let message = error.localizedDescription
                    report { $0.stop(); failed(message) }
                    return
                }
            }
            frame(pixels, time, report)
        }, failed: { error in
            let message = error.localizedDescription
            reportFailure { $0.stop(); failed(message) }
        })
    }

    /// State owned by the camera queue. `load` is also called while warming up, so it locks.
    private final class Work: @unchecked Sendable {
        private let lock = NSLock()
        private var analyzer: FaceAnalyzer?
        private var session: ScanSession?
        private var firstFrame: Double?
        private(set) var live: Live?

        func load(_ folder: URL) throws {
            lock.lock(); defer { lock.unlock() }
            if analyzer == nil { analyzer = try FaceAnalyzer(models: folder) }
        }

        func reset() { session = nil; firstFrame = nil; live = nil }

        func analyze(_ pixels: CVPixelBuffer) throws -> FaceAnalyzer.Result? { try analyzer?.analyze(pixels) }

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
                live = Live(similarity: similarity, realness: r.realness, missing: missing)
                self.session = session
                if verdict == .accepted, !keepGoing { return .accepted }
            }
            guard time - start >= seconds else { return nil }
            if case .keepLooking(let missing) = verdict { return .refused(missing, sawFace: session.sawFace) }
            return .accepted
        }
    }
}
