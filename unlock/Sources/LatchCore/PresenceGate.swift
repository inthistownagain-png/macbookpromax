import Foundation

/// Decides when a face seen by a locked Mac should start a scan by itself.
///
/// After you lock the Mac you are still in front of it. If any face started a scan, the Mac
/// would unlock again as you walk away. So a face only counts after nobody was in view for a
/// moment. After a refused scan the same rule stops it from scanning the same face forever.
///
/// With a `stayTime`, a face that stays in view that long counts too. That leaves time to walk
/// away after locking, and `UnlockPolicy` still stops after a few refused scans.
public struct PresenceGate: Sendable {
    public static let awayTime = 2.0
    public static let defaultStayTime = 5.0
    private let stayTime: Double?
    private var started: Double?
    private var mustLeaveFirst: Bool
    private var emptySince: Double?

    /// `alreadyAway` is for a display that was asleep: whoever wakes it has just arrived.
    public init(alreadyAway: Bool, stayTime: Double? = nil) {
        mustLeaveFirst = !alreadyAway
        self.stayTime = stayTime
    }

    /// Returns true when a scan should start.
    public mutating func update(faceVisible: Bool, time: Double) -> Bool {
        let waitingSince = started ?? time
        started = waitingSince
        guard faceVisible else {
            let since = emptySince ?? time
            emptySince = since
            if time - since >= Self.awayTime { mustLeaveFirst = false }
            return false
        }
        emptySince = nil
        let stayed = stayTime.map { time - waitingSince >= $0 } ?? false
        guard !mustLeaveFirst || stayed else { return false }
        mustLeaveFirst = true
        started = time
        return true
    }
}
