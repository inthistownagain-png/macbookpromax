import Foundation

/// One tile's place along the Dock's long axis.
public struct TileFrame: Equatable, Sendable {
    public var start: Double
    public var size: Double
    public var mid: Double { start + size / 2 }
    public var end: Double { start + size }
}

public struct TileSpec: Equatable, Sendable {
    /// Width relative to an icon: 1 for apps, wider for widgets, small for dividers.
    public var ratio: Double
    public var grows: Bool
    public init(ratio: Double = 1, grows: Bool = true) { self.ratio = ratio; self.grows = grows }
    public static let divider = TileSpec(ratio: 0.25, grows: false)
}

public enum DockLayout {
    /// 0 far from the pointer, 1 directly under it, smooth in between.
    public static func influence(distance: Double, reach: Double) -> Double {
        guard reach > 0, abs(distance) < reach else { return 0 }
        let c = cos(.pi / 2 * distance / reach)
        return c * c
    }

    /// Lays tiles out centered on `center`. With a pointer, nearby tiles grow, and the point under
    /// the pointer keeps its relative place so tiles don't slide away from the mouse.
    /// `amount` (0...1) eases the growth in and out.
    public static func frames(_ specs: [TileSpec], base: Double, peak: Double, gap: Double,
                              center: Double, pointer: Double? = nil, amount: Double = 1) -> [TileFrame] {
        let rest = place(specs.map { $0.ratio * base }, gap: gap, start: nil, center: center)
        guard let pointer, peak > base, amount > 0, let first = rest.first, let last = rest.last else { return rest }
        let reach = base * 3
        let sizes = zip(specs, rest).map { spec, f -> Double in
            guard spec.grows else { return f.size }
            // Measured from the tile's nearest edge past its half-icon core, so wide widgets peak across their width.
            let d = max(0, abs(pointer - f.mid) - max(0, f.size - base) / 2)
            return f.size * (1 + (peak / base - 1) * influence(distance: d, reach: reach) * amount)
        }
        let grown = place(sizes, gap: gap, start: 0, center: 0)
        let p = min(max(pointer, first.start), last.end)
        let shift: Double
        if let i = rest.lastIndex(where: { $0.start <= p }) {
            if p <= rest[i].end {
                let t = rest[i].size > 0 ? (p - rest[i].start) / rest[i].size : 0
                shift = p - (grown[i].start + t * grown[i].size)
            } else {
                shift = p - (grown[i].end + (p - rest[i].end))
            }
        } else { shift = 0 }
        return grown.map { TileFrame(start: $0.start + shift, size: $0.size) }
    }

    private static func place(_ sizes: [Double], gap: Double, start: Double?, center: Double) -> [TileFrame] {
        let total = sizes.reduce(0, +) + gap * Double(max(0, sizes.count - 1))
        var x = start ?? center - total / 2
        return sizes.map { s in defer { x += s + gap }; return TileFrame(start: x, size: s) }
    }

    /// The tile at a point. Gaps belong to the nearest tile so there are no dead spots.
    public static func hit(_ frames: [TileFrame], at p: Double, gap: Double) -> Int? {
        frames.firstIndex { p >= $0.start - gap / 2 && p <= $0.end + gap / 2 }
    }

    /// Shrinks icons until everything that must show fits.
    public static func fittedBase(_ specs: [TileSpec], base: Double, gap: Double, available: Double, minimum: Double = 20) -> Double {
        let units = specs.reduce(0) { $0 + $1.ratio }
        guard units > 0 else { return base }
        let room = available - gap * Double(max(0, specs.count - 1))
        return min(base, max(minimum, room / units))
    }
}

/// Which widgets show when there isn't room for all of them.
public struct WidgetOverflow: Equatable, Sendable {
    public var visible: Range<Int>
    public var pageCount: Int
    public var page: Int
    public var hasMore: Bool { pageCount > 1 }

    public static func split(count: Int, capacity: Int, mode: OverflowMode, page: Int) -> WidgetOverflow {
        if count <= capacity { return WidgetOverflow(visible: 0..<count, pageCount: 1, page: 0) }
        // The "next" or "stack" button takes one place.
        let size = max(1, capacity - 1)
        if mode == .stack { return WidgetOverflow(visible: 0..<size, pageCount: 2, page: 0) }
        let pages = (count + size - 1) / size
        let p = ((page % pages) + pages) % pages
        return WidgetOverflow(visible: p * size..<min(count, (p + 1) * size), pageCount: pages, page: p)
    }
}
