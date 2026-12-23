import Foundation

/// The scan animation as plain numbers, so it can be checked without a Mac. Original artwork:
/// a smiling face turns into tilted spinning rings, which settle into a circle with a tick.
public struct ScanArt: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case scanning
        /// `after` is how long scanning had been running, so the rings carry on from there.
        case success(after: Double)
        case failure(after: Double)
    }
    public struct Ring: Equatable, Sendable {
        /// Width divided by height: 1 is a full circle, 0 is seen from the edge.
        public var squash: Double
        public var rotation: Double
        public var lineWidth: Double
        public var opacity: Double
    }

    public var faceOpacity = 0.0
    /// 1 is a smile, 0 a straight mouth.
    public var smile = 1.0
    public var rings: [Ring] = []
    /// How much of the tick is drawn, 0...1.
    public var tick = 0.0
    /// Sideways shift for the "no" shake, in the same units as a radius of 1.
    public var shake = 0.0

    public static let successDuration = 1.15
    public static let failureDuration = 1.0

    public static func at(_ phase: Phase, time t: Double) -> ScanArt {
        var art = ScanArt()
        switch phase {
        case .scanning:
            art.faceOpacity = ramp(t, 0.05, 0.2) * (1 - ramp(t, 0.4, 0.6))
            art.rings = spinning(t)
        case .success(let before):
            let from = at(.scanning, time: before + t), k = ramp(t, 0, 0.3)
            art.faceOpacity = from.faceOpacity * (1 - k)
            art.rings = settle(from.rings, k)
            art.tick = ramp(t, 0.22, 0.45)
        case .failure(let before):
            let from = at(.scanning, time: before + t), k = ramp(t, 0, 0.25)
            art.rings = settle(from.rings, k)
            art.faceOpacity = max(k, from.faceOpacity)
            art.smile = 1 - k
            art.shake = 0.14 * sin(max(t - 0.15, 0) * 32) * exp(-max(t - 0.15, 0) * 6)
        }
        return art
    }

    private static func spinning(_ t: Double) -> [Ring] {
        let visible = ramp(t, 0.4, 0.65), full = ramp(t, 0.05, 0.2)
        return [
            // The first ring starts as the outline of the face.
            Ring(squash: 1 - visible * (1 - abs(cos(3.1 * t))), rotation: visible * 1.3 * t, lineWidth: 0.09, opacity: full),
            Ring(squash: abs(cos(4.3 * t + 1)), rotation: 0.8 - 1.7 * t, lineWidth: 0.055, opacity: 0.75 * visible),
            Ring(squash: abs(cos(2.4 * t + 2)), rotation: 2 + 0.9 * t, lineWidth: 0.04, opacity: 0.5 * visible),
        ]
    }

    private static func settle(_ rings: [Ring], _ k: Double) -> [Ring] {
        rings.enumerated().map { i, r in
            Ring(squash: r.squash + (1 - r.squash) * k, rotation: r.rotation, lineWidth: r.lineWidth + (0.09 - r.lineWidth) * k,
                 opacity: i == 0 ? r.opacity + (1 - r.opacity) * k : r.opacity * (1 - k))
        }
    }

    /// 0 before `a`, 1 after `b`, smooth in between.
    private static func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }
}
