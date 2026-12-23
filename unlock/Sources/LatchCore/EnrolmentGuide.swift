import Foundation

/// Walks through a few head positions and says when each one is held long enough.
public struct EnrolmentGuide: Sendable {
    public enum Pose: String, CaseIterable, Sendable { case straight, oneSide, otherSide, up, down }

    public static let holdTime = 0.5
    static let turn = 0.07
    static let nod = 0.05

    public private(set) var remaining = Pose.allCases
    private var baseline: (across: Double, down: Double)?
    private var firstSide = 1.0
    private var heldSince: Double?

    public init() {}

    public var current: Pose? { remaining.first }
    public var progress: Double { 1 - Double(remaining.count) / Double(Pose.allCases.count) }

    /// Returns the pose to save a sample for, once it has been held for `holdTime`.
    public mutating func add(_ landmarks: FaceLandmarks, time: Double) -> Pose? {
        guard let pose = current, let axes = landmarks.noseInFaceAxes,
              landmarks.eyeDistance >= ScanSession.minimumEyeDistance
        else { heldSince = nil; return nil }

        guard fits(pose, axes) else { heldSince = nil; return nil }
        guard let since = heldSince else { heldSince = time; return nil }
        guard time - since >= Self.holdTime else { return nil }

        if pose == .straight { baseline = axes }
        if pose == .oneSide, let b = baseline { firstSide = axes.across > b.across ? 1 : -1 }
        remaining.removeFirst()
        heldSince = nil
        return pose
    }

    /// Call when no face is visible.
    public mutating func lostFace() { heldSince = nil }

    private func fits(_ pose: Pose, _ now: (across: Double, down: Double)) -> Bool {
        guard let b = baseline else { return pose == .straight && abs(now.across) < 0.10 }
        let across = now.across - b.across, down = now.down - b.down
        // Large turns hide half the face, so they make poor samples.
        guard abs(across) < 0.22 else { return false }
        switch pose {
        case .straight: return true
        case .oneSide: return abs(across) >= Self.turn
        case .otherSide: return across * firstSide <= -Self.turn
        case .up: return down <= -Self.nod
        case .down: return down >= Self.nod
        }
    }
}
