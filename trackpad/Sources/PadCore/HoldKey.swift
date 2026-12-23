import Foundation

public enum HoldKey: String, Codable, CaseIterable, Sendable {
    case rightCommand, rightOption, rightControl, rightShift, function

    public var keyCode: UInt16 {
        switch self {
        case .rightCommand: return 54
        case .rightOption: return 61
        case .rightControl: return 62
        case .rightShift: return 60
        case .function: return 63
        }
    }

    /// The event flag that says this exact key, not its left twin, is down.
    public var deviceFlag: UInt64 {
        switch self {
        case .rightCommand: return 0x10
        case .rightOption: return 0x40
        case .rightControl: return 0x2000
        case .rightShift: return 0x04
        case .function: return 0x800000
        }
    }

    public var title: String {
        switch self {
        case .rightCommand: return "Right ⌘"
        case .rightOption: return "Right ⌥"
        case .rightControl: return "Right ⌃"
        case .rightShift: return "Right ⇧"
        case .function: return "fn"
        }
    }
}

/// Decides when holding the key counts. Using it in an ordinary shortcut, such as
/// Right ⌘ and C, must never open the pad.
public struct HoldKeyMachine {
    public enum Output: Equatable { case startTimer, activate, deactivate }
    private enum State { case idle, waiting, active, blocked }
    private var state = State.idle
    public init() {}

    public var isActive: Bool { state == .active }

    public mutating func keyDown() -> Output? {
        guard state == .idle else { return nil }
        state = .waiting
        return .startTimer
    }

    public mutating func timerFired() -> Output? {
        guard state == .waiting else { return nil }
        state = .active
        return .activate
    }

    /// Any other key, or a click before the pad has opened.
    public mutating func interrupted() -> Output? {
        defer { if state != .idle { state = .blocked } }
        return state == .active ? .deactivate : nil
    }

    public mutating func keyUp() -> Output? {
        defer { state = .idle }
        return state == .active ? .deactivate : nil
    }
}
