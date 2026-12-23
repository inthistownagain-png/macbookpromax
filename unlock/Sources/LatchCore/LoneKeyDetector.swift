import Foundation

/// Spots one key press with quiet around it, using only the system's key press counter.
///
/// macOS can hide which key was pressed while a password field is active. A single press then
/// quiet means "look at me"; several in a row means someone is typing a password.
public struct LoneKeyDetector: Sendable {
    public static let quietTime = 0.6
    private var lastCount: UInt32
    private var burst: UInt32 = 0
    private var lastChange = 0.0

    public init(count: UInt32) { lastCount = count }

    public mutating func update(count: UInt32, time: Double) -> Bool {
        if count != lastCount {
            burst = min(burst &+ (count &- lastCount), 1000)
            lastCount = count
            lastChange = time
            return false
        }
        guard burst > 0, time - lastChange >= Self.quietTime else { return false }
        defer { burst = 0 }
        return burst == 1
    }
}
