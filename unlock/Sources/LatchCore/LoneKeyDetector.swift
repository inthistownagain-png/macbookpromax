import Foundation

/// Spots a key press after a quiet moment, using only the system's key press counter.
///
/// macOS can hide which key was pressed while a password field is active. The first press may
/// mean "look at me", so it is reported at once. If more follow, someone is typing a password,
/// and the scan is stopped by the caller.
public struct LoneKeyDetector: Sendable {
    public static let quietTime = 1.0
    private var lastCount: UInt32
    private var lastChange = -Double.infinity

    public init(count: UInt32) { lastCount = count }

    public mutating func update(count: UInt32, time: Double) -> Bool {
        guard count != lastCount else { return false }
        defer { lastCount = count; lastChange = time }
        return count &- lastCount == 1 && time - lastChange >= Self.quietTime
    }
}
