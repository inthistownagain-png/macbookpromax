import Foundation

/// The scan animation as plain numbers, so it can be checked without a Mac. Original artwork:
/// a smiling face turns into spinning rings with motion blur, which settle into a circle with a tick.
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
    /// Overall size, for a small bounce when the tick lands.
    public var scale = 1.0

    public static let successDuration = 1.2
    public static let failureDuration = 1.0

    public static func at(_ phase: Phase, time t: Double) -> ScanArt {
        var art = ScanArt()
        switch phase {
        case .scanning:
            art.faceOpacity = ramp(t, 0.05, 0.2) * (1 - ramp(t, 0.42, 0.56))
            art.rings = spinning(t)
        case .success(let before):
            let from = at(.scanning, time: before + t), k = ramp(t, 0, 0.38)
            art.faceOpacity = from.faceOpacity * (1 - ramp(t, 0, 0.2))
            art.rings = settle(from.rings, k)
            art.tick = ramp(t, 0.3, 0.55)
            art.scale = 1 + 0.06 * sin(Double.pi * ramp(t, 0.3, 0.65))
        case .failure(let before):
            let from = at(.scanning, time: before + t), k = ramp(t, 0, 0.25)
            art.rings = settle(from.rings, k)
            art.faceOpacity = max(k, from.faceOpacity)
            art.smile = 1 - k
            art.shake = 0.14 * sin(max(t - 0.15, 0) * 32) * exp(-max(t - 0.15, 0) * 6)
        }
        return art
    }

    static let lineWidth = 0.1
    /// Turning speed, starting angle, tilt speed, starting tilt and line width of each ring.
    private static let orbits: [(turn: Double, turned: Double, tilt: Double, tilted: Double, width: Double)] = [
        (5.6, 0, 1.5, 0, 0.1), (6.9, 0.9, -2.2, 0.7, 0.07), (4.8, 1.9, 1.9, 2.1, 0.05), (7.6, 2.6, -1.4, 1.4, 0.035),
    ]
    /// Each ring is followed by fading copies of itself, which reads as motion blur.
    private static let trail = [1.0, 0.42, 0.24, 0.12]

    private static func spinning(_ t: Double) -> [Ring] {
        // The face's outline tips over first, then the other rings split off from it.
        let first = ramp(t, 0.38, 0.62), others = ramp(t, 0.46, 0.75), appeared = ramp(t, 0.05, 0.2)
        var rings: [Ring] = []
        for (i, o) in orbits.enumerated() {
            for (j, strength) in trail.enumerated() {
                let then = max(t - 0.38, 0) - Double(j) * 0.02
                let flat = abs(cos(o.turn * then + o.turned))
                let visible = (i == 0 ? (j == 0 ? appeared : first) : others * 0.85) * strength
                rings.append(Ring(squash: i == 0 ? 1 - first * (1 - flat) : flat,
                                  rotation: (i == 0 ? first : 1) * (o.tilt * then + o.tilted),
                                  lineWidth: o.width, opacity: visible))
            }
        }
        return rings
    }

    private static func settle(_ rings: [Ring], _ k: Double) -> [Ring] {
        rings.enumerated().map { i, r in
            Ring(squash: r.squash + (1 - r.squash) * k, rotation: r.rotation, lineWidth: r.lineWidth + (lineWidth - r.lineWidth) * k,
                 opacity: i == 0 ? r.opacity + (1 - r.opacity) * k : r.opacity * (1 - k))
        }
    }

    /// 0 before `a`, 1 after `b`, smooth in between.
    private static func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }
}
