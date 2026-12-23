import Foundation

/// Decides when a face seen by a locked Mac should start a scan by itself.
///
/// After you lock the Mac you are still in front of it. If any face started a scan, the Mac
/// would unlock again as you walk away. So a face only counts after nobody was in view for a
/// moment. After a refused scan the same rule stops it from scanning the same face forever.
public struct PresenceGate: Sendable {
    public static let awayTime = 2.0
    private var mustLeaveFirst: Bool
    private var emptySince: Double?

    /// `alreadyAway` is for a display that was asleep: whoever wakes it has just arrived.
    public init(alreadyAway: Bool) { mustLeaveFirst = !alreadyAway }

    /// Returns true when a scan should start.
    public mutating func update(faceVisible: Bool, time: Double) -> Bool {
        guard faceVisible else {
            let since = emptySince ?? time
            emptySince = since
            if time - since >= Self.awayTime { mustLeaveFirst = false }
            return false
        }
        emptySince = nil
        guard !mustLeaveFirst else { return false }
        mustLeaveFirst = true
        return true
    }
}
