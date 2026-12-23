import Foundation

/// The scan animation as plain lines, so it can be drawn and checked without a Mac.
///
/// While it looks, light runs from the face to its outline and on to four arcs around it, once a
/// second, and the face glances around and blinks. On a match the arcs close into rings that whirl
/// around the outline while the face turns over like a coin, with the tick on its back.
/// Original artwork. The radius of the outline is 1, y points down.
public struct ScanArt: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case scanning
        /// `after` is how long scanning had been running, so the motion carries on from there.
        case success(after: Double)
        case failure(after: Double)
    }
    public struct Line: Equatable, Sendable {
        public var points: [Vec2]
        public var closed = false
        public var width: Double
        /// 0 is the dark end of the colour, 1 the bright end.
        public var light: Double
        public var opacity = 1.0
    }
    public struct RGB: Equatable, Sendable {
        public var red, green, blue: Double
        func mixed(with o: RGB, _ k: Double) -> RGB {
            RGB(red: red + (o.red - red) * k, green: green + (o.green - green) * k, blue: blue + (o.blue - blue) * k)
        }
    }

    public var lines: [Line] = []
    /// Overall size, for the small bounce when the tick lands.
    public var scale = 1.0
    /// The bounce by itself, for the tile to swing along.
    public var landing = 0.0
    /// Sideways shift for the "no" shake.
    public var shift = 0.0
    /// 0...1: how far the colour has gone to green or to orange.
    public var success = 0.0, failure = 0.0
    /// Strength of the soft light around the lines.
    public var glow = 0.0

    public static let successDuration = 1.25
    public static let failureDuration = 1.15
    /// Radius that everything stays inside, the widest arcs and their line included.
    public static let extent = 1.45

    /// The colour of a line with this much light.
    public func color(light: Double) -> RGB {
        func shade(_ dark: RGB, _ bright: RGB) -> RGB { dark.mixed(with: bright, min(max(light, 0), 1)) }
        let blue = shade(RGB(red: 0.10, green: 0.27, blue: 0.62), RGB(red: 0.46, green: 0.93, blue: 1))
        let green = shade(RGB(red: 0.10, green: 0.45, blue: 0.24), RGB(red: 0.56, green: 1, blue: 0.62))
        let orange = shade(RGB(red: 0.55, green: 0.20, blue: 0.08), RGB(red: 1, green: 0.68, blue: 0.36))
        return blue.mixed(with: green, success).mixed(with: orange, failure)
    }

    public static func at(_ phase: Phase, time t: Double, calm: Bool = false) -> ScanArt {
        var art = ScanArt()
        let before: Double, matched: Double, refused: Double
        switch phase {
        case .scanning: (before, matched, refused) = (t, 0, 0)
        case .success(let b): (before, matched, refused) = (b + t, max(t, 0), 0)
        case .failure(let b): (before, matched, refused) = (b + t, 0, max(t, 0))
        }
        let beat = Beat(before)
        let turn = calm ? ramp(matched, 0, 0.3) : whirl.state(from: 0, to: 1, after: matched).value
        art.success = ramp(matched, 0.05, 0.4)
        art.failure = ramp(refused, 0, 0.12)
        let done = max(art.success, art.failure)
        let flash = bump(matched, 0.34, 0.5, 1.0)
        art.glow = 0.30 + 0.25 * beat.outline * (1 - done) + 0.55 * flash
        art.scale = 1 + 0.03 * beat.outline * (1 - done) - 0.05 * bump(matched, 0, 0.13, 0.32)
        if !calm, matched > 0.40 {
            let landed = Spring(response: 0.36, damping: 0.42).state(from: 0, speed: 1.5, to: 0, after: matched - 0.40).value
            art.landing = landed
            art.scale += landed
        }

        // The face, looking around and turning over like a coin.
        let flip = turn * Double.pi, front = cos(flip)
        var pose = calm ? Pose() : Pose.glancing(at: before)
        let calmDown = 1 - ramp(max(matched, refused), 0, 0.15)
        pose.yaw *= calmDown; pose.pitch *= calmDown
        pose.lids = 1 - (1 - pose.lids) * calmDown
        if refused > 0, !calm {
            // Shaking the head says no.
            let swing = sin(refused * 21) * exp(-refused * 4.2) * ramp(refused, 0, 0.06)
            pose.yaw += 0.75 * swing
            art.shift = 0.10 * swing
        }
        let outlineLight = lift(0.18 + 0.82 * beat.outline, to: 0.95, done)
        let faceLight = lift(0.12 + 0.88 * beat.face, to: 0.95, done)

        art.lines += rings(before: before, matched: matched, refused: refused, calm: calm)
        // Copies a moment behind read as motion blur while the outline turns.
        for j in (0..<4).reversed() {
            let late = whirl.state(from: 0, to: 1, after: matched - Double(j) * 0.013).value
            let squash = calm ? 1 : abs(cos(late * .pi)), speed = abs(late - turn)
            let strength = j == 0 ? 1 : (calm ? 0 : min(speed * 9, 1) * [0, 0.4, 0.22, 0.1][j])
            if strength > 0.01 {
                art.lines.append(Line(points: circle(radius: 1, squash: squash, axis: 0), closed: true, width: 0.13,
                                      light: outlineLight, opacity: strength))
            }
        }
        if calm ? turn < 1 : front > 0 {
            let seen = calm ? 1 - turn : min(front * 4, 1)
            art.lines += pose.lines(smile: 1 - 1.35 * ramp(refused, 0, 0.22), narrowed: calm ? 1 : front).map {
                Line(points: $0, width: 0.13, light: faceLight, opacity: seen)
            }
        }
        let drawn = ramp(matched, 0.24, 0.52)
        if drawn > 0, front < 0 || calm {
            let narrow = calm ? 1 : -front
            let tick = trimmed([Vec2(-0.45, 0.05), Vec2(-0.13, 0.37), Vec2(0.46, -0.34)], to: drawn)
            art.lines.append(Line(points: tick.map { Vec2($0.x * narrow, $0.y) }, width: 0.145, light: 1))
        }
        return art
    }

    // MARK: Light

    /// Where the wave of light is. It repeats every second and starts as the tile opens.
    struct Beat {
        var face = 0.0, outline = 0.0, arcs = 0.0
        init(_ time: Double) {
            let t = time - 0.15
            guard t > 0 else { return }
            let u = t - t.rounded(.down)
            face = ramp(u, 0, 0.09) * (1 - ramp(u, 0.05, 0.92))
            outline = bump(u, 0.02, 0.30, 0.85)
            arcs = bump(u, 0.10, 0.44, 0.98)
        }
    }

    // MARK: Arcs and rings

    private static let whirl = Spring(response: 0.62, damping: 0.80)
    /// Half turns until the tick lands, the axis each ring turns around, and how that axis drifts.
    /// Whole half turns leave every ring flat on the outline without any correction at the end.
    private static let orbits: [(turns: Double, axis: Double, drift: Double, width: Double)] = [
        (2, 0.95, 0.7, 0.10), (3, -0.75, -0.9, 0.08), (2, 1.75, 1.1, 0.06), (3, 0.30, -0.6, 0.05),
    ]

    private static func rings(before: Double, matched: Double, refused: Double, calm: Bool) -> [Line] {
        let there = ramp(before, 0.18, 0.5)
        let gone = max(ramp(matched, 0.34, 0.56), ramp(refused, 0, 0.22))
        guard there * (1 - gone) > 0.01 else { return [] }
        let beat = Beat(before)
        let closing = ramp(matched, 0, 0.2)
        let radius = 1 + 0.29 * (0.55 + 0.45 * there) * (1 - ramp(matched, 0, 0.3)) * (1 - 0.6 * ramp(refused, 0, 0.22)) + 0.02 * beat.arcs * (1 - closing)
        let reach = 0.56 + (Double.pi - 0.56) * closing
        var lines: [Line] = []
        for (i, orbit) in orbits.enumerated() {
            let middle = Double(i) * .pi / 2
            // The bright spot walks clockwise from arc to arc.
            let near = (1 + cos(middle + .pi / 2 - before * 2 * .pi * 0.8)) / 2
            let light = (0.10 + beat.arcs * (0.25 + 0.65 * near * near)) * (1 - closing) + 0.85 * closing
            for j in 0..<(matched > 0 && !calm ? 4 : 1) {
                let k = whirl.state(from: 0, to: 1, after: matched - Double(j) * 0.012).value
                let points = (0...48).map { n -> Vec2 in
                    let a = middle - reach + 2 * reach * Double(n) / 48
                    return calm ? Vec2(cos(a) * radius, sin(a) * radius)
                        : tilted(Vec2(cos(a) * radius, sin(a) * radius), squash: cos(orbit.turns * .pi * k), axis: orbit.axis + orbit.drift * k)
                }
                let trail = [1, 0.40, 0.22, 0.10][j] * (j == 0 ? 1 : closing)
                lines.append(Line(points: points, width: 0.11 + (orbit.width - 0.11) * closing, light: light,
                                  opacity: there * (1 - gone) * trail))
            }
        }
        return lines
    }

    /// Turns a flat point around an axis through the middle, seen from the front.
    private static func tilted(_ p: Vec2, squash: Double, axis: Double) -> Vec2 {
        let c = cos(axis), s = sin(axis)
        let along = p.x * c + p.y * s, across = (p.y * c - p.x * s) * squash
        return Vec2(along * c - across * s, along * s + across * c)
    }
    private static func circle(radius: Double, squash: Double, axis: Double) -> [Vec2] {
        (0..<72).map { n in
            let a = Double(n) / 72 * 2 * .pi
            return Vec2(cos(a) * radius * squash, sin(a) * radius)
        }
    }

    // MARK: Face

    struct Pose {
        /// Radians to the side and down.
        var yaw = 0.0, pitch = 0.0
        /// 1 is open, 0 closed.
        var lids = 1.0

        /// A glance every second beat, with a blink on the way as eyes do.
        static func glancing(at time: Double) -> Pose {
            let spots: [(Double, Double)] = [(0, 0), (-0.42, 0.05), (0.42, -0.05), (0, 0), (0.10, 0.30), (0, 0)]
            let step = max(time - 1.05, 0) / 0.95, n = Int(step), k = ramp(step - Double(n), 0, 0.34)
            guard time > 1.05 else { return Pose() }
            let a = spots[n % spots.count], b = spots[(n + 1) % spots.count]
            return Pose(yaw: a.0 + (b.0 - a.0) * k, pitch: a.1 + (b.1 - a.1) * k, lids: 1 - bump(step - Double(n), 0.02, 0.15, 0.32))
        }

        func lines(smile: Double, narrowed: Double) -> [[Vec2]] {
            var out: [[Vec2]] = []
            for x in [-0.33, 0.33] {
                // An eye closes to a dot and then to a short flat line.
                let tall = 0.115 * max(2 * lids - 1, 0), wide = 0.07 * max(1 - 2 * lids, 0)
                out.append([place(x - wide, -0.20 - tall, narrowed), place(x + wide, -0.20 + tall, narrowed)])
            }
            out.append((0...14).map { n in
                let k = Double(n) / 7 - 1
                return place(0.37 * k, 0.33 + 0.17 * smile * (1 - k * k) - 0.05 * smile, narrowed)
            })
            return out
        }
        /// Puts a point of the face on a drum, turns the drum and looks at it from the front.
        private func place(_ x: Double, _ y: Double, _ narrowed: Double) -> Vec2 {
            let z = max(1 - x * x, 0).squareRoot()
            let turned = Vec2(x * cos(yaw) + z * sin(yaw), y), deep = z * cos(yaw) - x * sin(yaw)
            return Vec2(turned.x * narrowed, turned.y * cos(pitch) + deep * sin(pitch))
        }
    }

    // MARK: Helpers

    private static func trimmed(_ points: [Vec2], to part: Double) -> [Vec2] {
        func length(_ a: Vec2, _ b: Vec2) -> Double { ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() }
        var left = zip(points, points.dropFirst()).map { length($0, $1) }.reduce(0, +) * part
        var out = [points[0]]
        for (a, b) in zip(points, points.dropFirst()) where left > 0 {
            let l = length(a, b), k = min(left / l, 1)
            out.append(Vec2(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k))
            left -= l
        }
        return out
    }
    private static func lift(_ value: Double, to end: Double, _ k: Double) -> Double { value + (end - value) * k }

    /// 0 before `a`, 1 after `b`, smooth in between.
    static func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }
    /// Up from `a` to a peak and down again until `b`.
    static func bump(_ t: Double, _ a: Double, _ peak: Double, _ b: Double) -> Double {
        t < peak ? ramp(t, a, peak) : 1 - ramp(t, peak, b)
    }
}
