import Foundation

/// A damped spring from rest or from any speed, so a move can be turned around half way without a
/// jump. The closed-form step follows `stepSpring` in Liquid Glass UI (MIT, see THIRD_PARTY.md).
public struct Spring: Equatable, Sendable {
    /// Seconds for one swing without damping.
    public var response: Double
    /// 1 stops without overshooting, lower values bounce.
    public var damping: Double
    public init(response: Double, damping: Double) { self.response = response; self.damping = damping }

    /// Position and speed after `t` seconds on the way to `target`.
    public func state(from start: Double, speed: Double = 0, to target: Double, after t: Double) -> (value: Double, speed: Double) {
        guard t > 0 else { return (start, speed) }
        let omega = 2 * Double.pi / response, d = start - target
        if damping > 0.9995 {
            let b = speed + omega * d, e = exp(-omega * t)
            let x = (d + b * t) * e
            return (target + x, b * e - omega * x)
        }
        let wd = omega * (1 - damping * damping).squareRoot(), decay = damping * omega
        let b = (speed + decay * d) / wd, e = exp(-decay * t)
        let x = (d * cos(wd * t) + b * sin(wd * t)) * e
        return (target + x, e * wd * (b * cos(wd * t) - d * sin(wd * t)) - decay * x)
    }
}

/// One number that is always on its way to a target.
public struct Moving: Equatable, Sendable {
    private var start: Double, speed = 0.0, began = 0.0, target: Double
    private var spring = Spring(response: 0.4, damping: 1)

    public init(_ value: Double) { start = value; target = value }
    public func value(at time: Double) -> Double { spring.state(from: start, speed: speed, to: target, after: time - began).value }
    /// Heads for a new target and keeps the speed it has.
    public mutating func move(to target: Double, with spring: Spring, at time: Double) {
        let now = self.spring.state(from: start, speed: speed, to: self.target, after: time - began)
        (start, speed, began, self.target, self.spring) = (now.value, now.speed, time, target, spring)
    }
}

/// The black tile that swells out of the notch. Width and height swing at different speeds, so it
/// wobbles like a drop instead of growing like a box. 0 is the notch, 1 the open tile.
public struct Island: Equatable, Sendable {
    private var width = Moving(0), height = Moving(0), content = Moving(0)
    /// Without bounces, for people who turned on Reduce Motion.
    public var calm = false
    public init(calm: Bool = false) { self.calm = calm }

    public static let closingTime = 0.42

    public mutating func open(at time: Double) {
        width.move(to: 1, with: Spring(response: 0.40, damping: calm ? 1 : 0.70), at: time)
        height.move(to: 1, with: Spring(response: 0.50, damping: calm ? 1 : 0.64), at: time)
        content.move(to: 1, with: Spring(response: 0.46, damping: calm ? 1 : 0.74), at: time)
    }
    public mutating func close(at time: Double) {
        // What is on the tile goes first, then the tile runs back into the notch.
        content.move(to: 0, with: Spring(response: 0.24, damping: 1), at: time)
        width.move(to: 0, with: Spring(response: 0.40, damping: 1), at: time)
        height.move(to: 0, with: Spring(response: 0.34, damping: 1), at: time)
    }

    public struct Frame: Equatable, Sendable {
        public var width, height, corner: Double
        /// How far the drawing has come up: 0 hidden and blurred, 1 there. It can pass 1 a little.
        public var content: Double
        /// 0 for the bare notch, 1 for the open tile. Never outside that range.
        public var openness: Double
    }
    /// `bounce` is `ScanArt.landing`: the tile dips and narrows a little when the tick lands.
    public func frame(at time: Double, notch: Vec2, open: Vec2, bounce: Double = 0) -> Frame {
        let w = max(width.value(at: time), 0), h = max(height.value(at: time), 0), c = max(content.value(at: time), 0)
        let size = Vec2(notch.x + (open.x - notch.x) * w - 50 * bounce, notch.y + (open.y - notch.y) * h + 80 * bounce)
        let openness = min(h, 1)
        return Frame(width: size.x, height: size.y, corner: min(9 + 41 * openness, size.y / 2, size.x / 2), content: c, openness: openness)
    }

    /// The tile's edge around x = 0, hanging from y = 0. The top flares out into the screen's edge
    /// and the bottom corners ease in and out of the straight sides.
    public static func outline(_ f: Frame) -> [Vec2] {
        let half = f.width / 2, flare = min(9 * f.openness, max(f.height - f.corner, 0)), r = f.corner
        var side: [Vec2] = []
        for i in 0...8 {
            let a = Double(i) / 8 * .pi / 2
            side.append(Vec2(half + flare * (1 - sin(a)), flare * (1 - cos(a))))
        }
        for i in 0...24 {
            // A squircle corner: exponent 2 would be a plain circle.
            let a = Double(i) / 24 * .pi / 2, n = 2 / 2.5
            side.append(Vec2(half - r + r * pow(max(cos(a), 0), n), f.height - r + r * pow(max(sin(a), 0), n)))
        }
        return side + side.reversed().map { Vec2(-$0.x, $0.y) }
    }
}
