import Foundation

/// How sure the app must be before it types the password.
///
/// The match limits come from 7,925 photos of 2,071 people (Labeled Faces in the Wild), with
/// five enrolled photos per person. Rates below are for a single frame of a random stranger;
/// relatives and lookalikes will pass more often. See SECURITY.md.
public enum Strictness: String, CaseIterable, Codable, Sendable {
    case relaxed, standard, strict

    /// Strangers accepted per frame: about 1 in 6,000 / 1 in 32,000 / 1 in 300,000.
    /// Own photos refused per frame: about 0.4 % / 0.9 % / 3.3 %.
    public var minimumSimilarity: Float {
        switch self { case .relaxed: 0.45; case .standard: 0.50; case .strict: 0.55 }
    }
    /// Median "this is a live face" score needed over the scan.
    public var minimumRealness: Double {
        switch self { case .relaxed: 0.60; case .standard: 0.80; case .strict: 0.90 }
    }
    public var minimumMatchingFrames: Int {
        switch self { case .relaxed: 3; case .standard: 5; case .strict: 8 }
    }
    /// Seconds the face must have been in view.
    var minimumDuration: Double { self == .strict ? 0.6 : 0.25 }
    public enum Movement: Sendable { case none, blinkOrTurn, blinkAndTurn }
    public var movement: Movement {
        switch self { case .relaxed: .none; case .standard: .blinkOrTurn; case .strict: .blinkAndTurn }
    }
}

/// One look of the owner: several embeddings taken at slightly different angles.
public struct SavedFace: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var samples: [[Float]]
    /// How open this person's eyes were when saved, to tell later whether they are awake.
    public var eyeOpenness: Double
    public init(id: UUID = UUID(), name: String, samples: [[Float]], eyeOpenness: Double = 0) {
        self.id = id; self.name = name; self.eyeOpenness = eyeOpenness; self.samples = samples.compactMap(FaceMatcher.normalized)
    }
}

public enum FaceMatcher {
    public static func normalized(_ v: [Float]) -> [Float]? {
        let length = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length.isFinite, length > 1e-6 else { return nil }
        return v.map { $0 / length }
    }

    /// Cosine similarity of two already normalized vectors. -1 when they don't fit together.
    public static func similarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return -1 }
        var sum: Float = 0
        for i in a.indices { sum += a[i] * b[i] }
        return sum.isFinite ? sum : -1
    }

    /// Mean of the two closest samples, so one odd sample can't open the Mac by itself.
    public static func score(_ embedding: [Float], against face: SavedFace) -> Float {
        guard let probe = normalized(embedding), face.samples.count >= 2 else { return -1 }
        let best = face.samples.map { similarity(probe, $0) }.sorted(by: >)
        return (best[0] + best[1]) / 2
    }

    /// The closest saved face and its score.
    public static func best(_ embedding: [Float], in faces: [SavedFace]) -> (score: Float, face: SavedFace?) {
        faces.map { (score: score(embedding, against: $0), face: Optional($0)) }
            .max { $0.score < $1.score } ?? (-1, nil)
    }
}
