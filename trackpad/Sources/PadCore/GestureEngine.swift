import Foundation

/// Turns raw finger positions into slider, button and drawing events.
///
/// Feed it every frame, even while inactive: it has to know which fingers were
/// already resting on the pad when the hold key went down, so it can ignore them.
public struct GestureEngine {
    public enum Event: Equatable {
        case sliderBegan(PadEdge)
        /// Travel since the last event, where 1 is the full length of the edge.
        case sliderMoved(PadEdge, Double)
        case sliderEnded(PadEdge)
        case buttonHighlighted(Int?)
        case buttonFired(Int)
        case strokeUpdated([PadPoint])
        /// Points are in units of pad height, so shapes keep their real proportions.
        case strokeEnded([PadPoint])
        case strokeCancelled
    }

    public struct Zones: Equatable {
        public var edgeWidth = 0.13
        public var bottomHeight = 0.18
        public var buttonHeight = 0.22
        public init() {}
    }

    private enum Role {
        case ignored
        case slider(PadEdge, last: PadPoint, moving: Bool)
        case button(Int, highlighted: Bool)
        case stroke
    }

    private struct TouchKey: Hashable { let device: Int; let id: Int }

    public let zones: Zones
    public private(set) var isActive = false
    private var edges: Set<PadEdge> = []
    private var buttonCount = 0
    private var present: [Int: Set<Int>] = [:]
    private var roles: [TouchKey: Role] = [:]
    private var activeDevice: Int?
    private var stroke: [PadPoint] = []

    private let sliderStart = 0.015
    private let minimumStrokeLength = 0.15
    private let maximumStrokePoints = 3000

    public init(zones: Zones = Zones()) { self.zones = zones }

    public mutating func begin(edges: Set<PadEdge>, buttonCount: Int) {
        isActive = true
        self.edges = edges
        self.buttonCount = min(max(buttonCount, 0), PadLayout.maxButtons)
        activeDevice = nil
        stroke = []
        roles = [:]
        for (device, ids) in present {
            for id in ids { roles[TouchKey(device: device, id: id)] = .ignored }
        }
    }

    /// Ends the session. Nothing fires on release, so letting go of the key is always safe.
    public mutating func end() -> [Event] {
        guard isActive else { return [] }
        var events: [Event] = []
        for role in roles.values {
            switch role {
            case .slider(let edge, _, moving: true): events.append(.sliderEnded(edge))
            case .button(_, highlighted: true): events.append(.buttonHighlighted(nil))
            case .stroke: events.append(.strokeCancelled)
            default: break
            }
        }
        isActive = false
        roles = [:]
        stroke = []
        return events
    }

    /// Forgets all fingers, for when the devices are reconnected.
    public mutating func reset() -> [Event] {
        let events = end()
        present = [:]
        return events
    }

    public mutating func process(_ frame: TouchFrame) -> [Event] {
        let ids = Set(frame.touches.map(\.id))
        let lifted = (present[frame.device] ?? []).subtracting(ids)
        present[frame.device] = ids
        guard isActive else { return [] }

        var events: [Event] = []
        for id in lifted.sorted() { lift(TouchKey(device: frame.device, id: id), &events) }

        for touch in frame.touches {
            let key = TouchKey(device: frame.device, id: touch.id)
            if roles[key] != nil {
                move(key, touch.position, frame.aspect, &events)
            } else if activeDevice == nil || activeDevice == frame.device {
                activeDevice = frame.device
                land(key, touch.position, frame.aspect, &events)
            } else {
                roles[key] = .ignored
            }
        }
        return events
    }

    // MARK: - Finger lifecycle

    private mutating func land(_ key: TouchKey, _ p: PadPoint, _ aspect: Double, _ events: inout [Event]) {
        if buttonCount > 0, p.y >= 1 - zones.buttonHeight {
            // One button at a time.
            if roles.values.contains(where: { if case .button = $0 { return true } else { return false } }) {
                roles[key] = .ignored
                return
            }
            let index = buttonIndex(p)
            roles[key] = .button(index, highlighted: true)
            events.append(.buttonHighlighted(index))
        } else if let edge = edge(at: p) {
            let taken = roles.values.contains {
                if case .slider(edge, _, _) = $0 { return true } else { return false }
            }
            roles[key] = taken ? .ignored : .slider(edge, last: p, moving: false)
        } else {
            let drawing = roles.filter { if case .stroke = $0.value { return true } else { return false } }
            if let other = drawing.first {
                // A second finger means this isn't a drawing.
                roles[other.key] = .ignored
                roles[key] = .ignored
                stroke = []
                events.append(.strokeCancelled)
            } else {
                roles[key] = .stroke
                stroke = [PadPoint(p.x * aspect, p.y)]
            }
        }
    }

    private mutating func move(_ key: TouchKey, _ p: PadPoint, _ aspect: Double, _ events: inout [Event]) {
        guard let role = roles[key] else { return }
        switch role {
        case .ignored:
            break
        case .slider(let edge, let last, let moving):
            let delta = edge == .bottom ? p.x - last.x : p.y - last.y
            if !moving {
                guard abs(delta) >= sliderStart else { return }
                events.append(.sliderBegan(edge))
            } else {
                guard delta != 0 else { return }
                events.append(.sliderMoved(edge, delta))
            }
            roles[key] = .slider(edge, last: p, moving: true)
        case .button(let index, let wasHighlighted):
            // A little slack below the strip, so a finger that rolls still counts.
            let inside = p.y >= 1 - zones.buttonHeight - 0.05 && buttonIndex(p) == index
            guard inside != wasHighlighted else { return }
            roles[key] = .button(index, highlighted: inside)
            events.append(.buttonHighlighted(inside ? index : nil))
        case .stroke:
            let point = PadPoint(p.x * aspect, p.y)
            guard let last = stroke.last, last.distance(to: point) > 0.002,
                  stroke.count < maximumStrokePoints else { return }
            stroke.append(point)
            events.append(.strokeUpdated(stroke))
        }
    }

    private mutating func lift(_ key: TouchKey, _ events: inout [Event]) {
        guard let role = roles.removeValue(forKey: key) else { return }
        switch role {
        case .slider(let edge, _, moving: true):
            events.append(.sliderEnded(edge))
        case .button(let index, highlighted: true):
            events.append(.buttonHighlighted(nil))
            events.append(.buttonFired(index))
        case .stroke:
            let finished = stroke
            stroke = []
            events.append(ShapeRecognizer.length(finished) >= minimumStrokeLength
                          ? .strokeEnded(finished) : .strokeCancelled)
        case .ignored, .slider, .button:
            break
        }
    }

    private func buttonIndex(_ p: PadPoint) -> Int {
        min(max(Int(p.x * Double(buttonCount)), 0), buttonCount - 1)
    }

    private func edge(at p: PadPoint) -> PadEdge? {
        // How deep into each strip the finger is; the deepest wins in a corner.
        let depths: [(PadEdge, Double)] = [
            (.left, 1 - p.x / zones.edgeWidth),
            (.right, 1 - (1 - p.x) / zones.edgeWidth),
            (.bottom, 1 - p.y / zones.bottomHeight),
        ]
        return depths.filter { edges.contains($0.0) && $0.1 > 0 }.max { $0.1 < $1.1 }?.0
    }
}

/// Collects small movements into whole steps.
public struct StepAccumulator {
    public let stepSize: Double
    private var carry = 0.0
    public init(stepSize: Double) { self.stepSize = stepSize }

    public mutating func add(_ delta: Double) -> Int {
        carry += delta
        // The tolerance keeps ten moves of 0.01 equal to one move of 0.1.
        let steps = (carry / stepSize + (carry < 0 ? -1e-9 : 1e-9)).rounded(.towardZero)
        carry -= steps * stepSize
        return Int(steps)
    }
}
