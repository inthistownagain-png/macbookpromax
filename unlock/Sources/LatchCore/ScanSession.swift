import Foundation

/// Everything the analyzer learned from one camera frame that contains a face.
public struct FaceObservation: Sendable {
    public var time: Double
    public var landmarks: FaceLandmarks
    /// Similarity to the closest saved face.
    public var similarity: Float
    /// 0...1 from the liveness models. nil when they didn't run on this frame.
    public var realness: Double?
    /// The face sits inside a clean rectangle, like a phone, tablet or printed photo.
    public var insideDeviceShape: Bool
    /// Eye openness stored with the closest saved face.
    public var usualEyeOpenness: Double

    public init(time: Double, landmarks: FaceLandmarks, similarity: Float, realness: Double?,
                insideDeviceShape: Bool,
                usualEyeOpenness: Double = 0) {
        self.time = time; self.landmarks = landmarks; self.similarity = similarity
        self.realness = realness; self.insideDeviceShape = insideDeviceShape
        self.usualEyeOpenness = usualEyeOpenness
    }
}

/// Collects observations of one uninterrupted face and decides when there is enough proof.
/// All proof must come from the same unbroken track. If the face vanishes or jumps, it starts
/// again, so one person can't blink for a photo of somebody else.
public struct ScanSession: Sendable {
    public enum Missing: String, Sendable, CaseIterable {
        case face, match, eyesOpen, realness, movement, deviceShape
    }
    public enum Verdict: Equatable, Sendable {
        case keepLooking(Missing)
        case accepted
    }

    static let maximumGap = 0.5
    static let minimumEyeDistance = 36.0
    static let minimumDuration = 0.6
    static let historyLimit = 400

    public let strictness: Strictness
    public private(set) var track: [FaceObservation] = []
    /// True once any usable face was seen. A scan that saw nobody isn't a failed attempt.
    public private(set) var sawFace = false

    public init(strictness: Strictness) { self.strictness = strictness }

    public mutating func add(_ o: FaceObservation) -> Verdict {
        guard o.landmarks.eyeDistance >= Self.minimumEyeDistance, o.similarity.isFinite else {
            return verdict
        }
        if let last = track.last {
            let jump = (o.landmarks.eyeMiddle - last.landmarks.eyeMiddle).length
            let size = o.landmarks.eyeDistance / last.landmarks.eyeDistance
            let gap = o.time - last.time
            if gap <= 0 { return verdict }
            if gap > Self.maximumGap || jump > 1.2 * last.landmarks.eyeDistance || size > 1.5 || size < 0.67 {
                track.removeAll()
            }
        }
        sawFace = true
        track.append(o)
        if track.count > Self.historyLimit { track.removeFirst(track.count - Self.historyLimit) }
        return verdict
    }

    public var verdict: Verdict {
        guard let first = track.first, let last = track.last else { return .keepLooking(.face) }

        // Side views score low even for the owner, so only near-frontal frames are judged.
        let frontal = track.filter { abs($0.landmarks.noseInFaceAxes?.across ?? 1) < 0.22 }
        let matching = frontal.filter { $0.similarity >= strictness.minimumSimilarity }
        guard matching.count >= strictness.minimumMatchingFrames,
              Double(matching.count) >= 0.7 * Double(frontal.count),
              last.time - first.time >= Self.minimumDuration,
              last.similarity >= strictness.minimumSimilarity
        else { return .keepLooking(.match) }

        // Closed eyes can mean someone is holding the Mac up to a sleeping owner.
        let openness = matching.map(\.landmarks.eyeOpenness).sorted()
        guard openness[openness.count * 3 / 4] >= 0.6 * last.usualEyeOpenness else { return .keepLooking(.eyesOpen) }

        let shaped = track.filter(\.insideDeviceShape).count
        guard Double(shaped) < 0.3 * Double(track.count) else { return .keepLooking(.deviceShape) }

        let scores = track.compactMap(\.realness).sorted()
        guard scores.count >= 3, scores[scores.count / 2] >= strictness.minimumRealness else {
            return .keepLooking(.realness)
        }

        let moved: Bool
        switch strictness.movement {
        case .none: moved = true
        case .blinkOrTurn: moved = Movement.blinked(track) || Movement.turned(track)
        case .blinkAndTurn: moved = Movement.blinked(track) && Movement.turned(track)
        }
        return moved ? .accepted : .keepLooking(.movement)
    }
}

/// Signs of life that a still picture can't give.
public enum Movement {
    /// The head turned in depth. A flat picture can't change these numbers much.
    public static func turned(_ track: [FaceObservation], atLeast range: Double = 0.08) -> Bool {
        let across = track.compactMap { $0.landmarks.noseInFaceAxes?.across }.sorted()
        guard across.count >= 8 else { return false }
        let low = across[across.count / 10], high = across[across.count - 1 - across.count / 10]
        return high - low >= range
    }

    /// The eyes went open, closed, open within half a second while the head held still.
    public static func blinked(_ track: [FaceObservation]) -> Bool {
        guard track.count >= 6 else { return false }
        let sorted = track.map(\.landmarks.eyeOpenness).sorted()
        let open = sorted[sorted.count * 3 / 4]
        guard open > 0.12 else { return false }
        var before: FaceObservation?
        var closed = false
        for o in track {
            let ratio = o.landmarks.eyeOpenness / open
            if ratio >= 0.85 {
                if closed, let b = before, o.time - b.time <= 0.5 {
                    let shift = (o.landmarks.nose - b.landmarks.nose).length
                    if shift < 0.2 * b.landmarks.eyeDistance { return true }
                }
                before = o; closed = false
            } else if ratio <= 0.6 {
                closed = before != nil
            }
        }
        return false
    }
}
