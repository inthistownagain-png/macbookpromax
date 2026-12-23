import Foundation

/// Compares drawn strokes with taught ones. Direction and orientation count:
/// a line drawn upward is a different shape from one drawn to the right.
public enum ShapeRecognizer {
    static let pointCount = 48
    /// Largest accepted average distance, as a share of the shape's size.
    static let acceptDistance = 0.11
    /// How much further away the runner-up must be.
    static let clearMargin = 1.35
    /// Largest distance between two of the three teaching drawings.
    static let teachingDistance = 0.16
    /// Closer than this to an existing shape and the two would be confused.
    static let conflictDistance = 0.13

    public struct Match: Equatable {
        public let gestureID: UUID
        public let distance: Double
    }

    public static func recognize(_ stroke: [PadPoint], in gestures: [ShapeGesture]) -> Match? {
        guard let candidate = normalize(stroke) else { return nil }
        let ranked = gestures.compactMap { gesture -> Match? in
            guard let distance = distance(candidate, to: gesture) else { return nil }
            return Match(gestureID: gesture.id, distance: distance)
        }.sorted { $0.distance < $1.distance }
        guard let best = ranked.first, best.distance <= acceptDistance else { return nil }
        if ranked.count > 1, ranked[1].distance < best.distance * clearMargin { return nil }
        return best
    }

    static func distance(_ candidate: [PadPoint], to gesture: ShapeGesture) -> Double? {
        gesture.samples.compactMap(normalize).map { meanDistance(candidate, $0) }.min()
    }

    static func meanDistance(_ a: [PadPoint], _ b: [PadPoint]) -> Double {
        zip(a, b).reduce(0) { $0 + $1.0.distance(to: $1.1) } / Double(pointCount)
    }

    static func length(_ points: [PadPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// Evenly spaced points, centered, scaled so the longer side is 1.
    static func normalize(_ points: [PadPoint]) -> [PadPoint]? {
        let total = length(points)
        guard points.count >= 2, total.isFinite, total > 0.0001 else { return nil }
        let spacing = total / Double(pointCount - 1)
        var result = [points[0]]
        var previous = points[0]
        var travelled = 0.0
        var index = 1
        while index < points.count, result.count < pointCount {
            let segment = previous.distance(to: points[index])
            if segment > 0, travelled + segment >= spacing {
                let t = (spacing - travelled) / segment
                let point = PadPoint(previous.x + t * (points[index].x - previous.x),
                                     previous.y + t * (points[index].y - previous.y))
                result.append(point)
                previous = point
                travelled = 0
            } else {
                travelled += segment
                previous = points[index]
                index += 1
            }
        }
        while result.count < pointCount { result.append(points[points.count - 1]) }

        let xs = result.map(\.x), ys = result.map(\.y)
        let size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard size > 0 else { return nil }
        let cx = xs.reduce(0, +) / Double(pointCount), cy = ys.reduce(0, +) / Double(pointCount)
        return result.map { PadPoint(($0.x - cx) / size, ($0.y - cy) / size) }
    }
}

/// Teaches one shape from three drawings.
public struct TeachingSession {
    public static let drawingsNeeded = 3

    public enum Outcome: Equatable {
        case accepted(remaining: Int)
        case inconsistent
        case tooSimilar(to: String)
        case finished
    }

    public private(set) var samples: [[PadPoint]] = []
    private let existing: [ShapeGesture]

    public init(existing: [ShapeGesture]) { self.existing = existing }

    public mutating func add(_ stroke: [PadPoint]) -> Outcome {
        guard samples.count < Self.drawingsNeeded else { return .finished }
        guard let candidate = ShapeRecognizer.normalize(stroke) else { return .inconsistent }
        let conflict = existing.first {
            (ShapeRecognizer.distance(candidate, to: $0) ?? .infinity) < ShapeRecognizer.conflictDistance
        }
        if let conflict { return .tooSimilar(to: conflict.name) }
        let matchesOthers = samples.compactMap(ShapeRecognizer.normalize).allSatisfy {
            ShapeRecognizer.meanDistance(candidate, $0) <= ShapeRecognizer.teachingDistance
        }
        guard matchesOthers else { return .inconsistent }
        samples.append(stroke)
        let remaining = Self.drawingsNeeded - samples.count
        return remaining == 0 ? .finished : .accepted(remaining: remaining)
    }

    public mutating func restart() { samples = [] }
}
