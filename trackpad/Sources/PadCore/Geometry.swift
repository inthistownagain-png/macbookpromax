import Foundation

public struct PadPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    func distance(to other: PadPoint) -> Double {
        ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
    }
}

/// One finger. Position is 0...1 on both axes with the origin at the bottom left.
public struct PadTouch: Equatable, Sendable {
    public var id: Int
    public var position: PadPoint
    public init(id: Int, position: PadPoint) { self.id = id; self.position = position }
}

/// Every finger currently pressed on one device.
public struct TouchFrame: Equatable, Sendable {
    public var device: Int
    public var aspect: Double
    public var touches: [PadTouch]
    public init(device: Int = 0, aspect: Double = 1.6, touches: [PadTouch]) {
        self.device = device
        self.aspect = aspect
        self.touches = touches
    }
}

public enum PadEdge: String, Codable, CaseIterable, Sendable {
    case left, right, bottom
}
