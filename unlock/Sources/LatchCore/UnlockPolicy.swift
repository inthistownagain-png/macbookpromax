import Foundation

/// The rules for when to look, when to type and when to stop. It has no side effects:
/// events go in, commands come out, and the Mac layer carries them out.
public struct UnlockPolicy: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case screenLocked
        case screenUnlocked
        /// The display woke up, or the screen saver ended.
        case woke
        case spacePressed
        /// Someone came into view while the camera was watching.
        case faceAppeared
        case scanMatched
        case scanFailed(sawFace: Bool)
        case scanCancelled
        /// Some time after typing, the Mac is still locked.
        case stillLockedAfterTyping
        /// The password was not sent (for example, the lock state changed).
        case typingAborted
        case passwordReplaced
    }
    public enum Command: Equatable, Sendable {
        case startScan
        case stopScan
        case typePassword
        case askForNewPassword
    }
    enum Phase: Equatable, Sendable { case idle, scanning, waitingForUnlock }

    public static let maximumFailedScans = 5
    public static let maximumRejectedPasswords = 2

    /// Saved face and password are loaded (after Touch ID).
    public var isArmed = false
    public var isPaused = false
    public var scanOnWake = true
    public var scanOnSpace = true
    public var watchWhileLocked = true

    public private(set) var isLocked = false
    public private(set) var failedScans = 0
    public private(set) var rejectedPasswords: Int
    var phase = Phase.idle

    /// `rejectedPasswords` is kept across launches, so a restart doesn't grant new tries.
    public init(rejectedPasswords: Int = 0) { self.rejectedPasswords = max(0, rejectedPasswords) }

    public var needsNewPassword: Bool { rejectedPasswords >= Self.maximumRejectedPasswords }
    public var isScanning: Bool { phase == .scanning }
    public var hasGivenUp: Bool { failedScans >= Self.maximumFailedScans }

    public mutating func handle(_ event: Event) -> [Command] {
        switch event {
        case .screenLocked:
            // Never scan right here: whoever locks the Mac by hand is still in front of it.
            let wasScanning = isScanning
            if !isLocked { failedScans = 0 }
            isLocked = true
            phase = .idle
            return wasScanning ? [.stopScan] : []

        case .screenUnlocked:
            let wasScanning = isScanning
            if phase == .waitingForUnlock { rejectedPasswords = 0 }
            isLocked = false
            failedScans = 0
            phase = .idle
            return wasScanning ? [.stopScan] : []

        case .woke: return scanOnWake ? tryToScan() : []
        case .spacePressed: return scanOnSpace ? tryToScan() : []
        case .faceAppeared: return watchWhileLocked ? tryToScan() : []

        case .scanMatched:
            guard phase == .scanning else { return [] }
            guard isLocked, isArmed, !isPaused, !needsNewPassword else { phase = .idle; return [] }
            phase = .waitingForUnlock
            return [.typePassword]

        case .scanFailed(let sawFace):
            guard phase == .scanning else { return [] }
            phase = .idle
            if sawFace { failedScans += 1 }
            return []

        case .scanCancelled:
            if phase == .scanning { phase = .idle }
            return []

        case .stillLockedAfterTyping:
            guard phase == .waitingForUnlock else { return [] }
            phase = .idle
            rejectedPasswords += 1
            return needsNewPassword ? [.askForNewPassword] : []

        case .typingAborted:
            if phase == .waitingForUnlock { phase = .idle }
            return []

        case .passwordReplaced:
            rejectedPasswords = 0
            return []
        }
    }

    /// Why a wake or Space press wouldn't start a scan right now. nil when it would.
    public enum Obstacle: Equatable, Sendable { case notLocked, notArmed, paused, needsNewPassword, gaveUp, busy }
    public var obstacle: Obstacle? {
        if !isLocked { return .notLocked }
        if !isArmed { return .notArmed }
        if isPaused { return .paused }
        if needsNewPassword { return .needsNewPassword }
        if hasGivenUp { return .gaveUp }
        return phase == .idle ? nil : .busy
    }

    /// Whether the camera should be watching for someone to arrive.
    public var shouldWatch: Bool { watchWhileLocked && obstacle == nil }

    private mutating func tryToScan() -> [Command] {
        guard obstacle == nil else { return [] }
        phase = .scanning
        return [.startScan]
    }
}
