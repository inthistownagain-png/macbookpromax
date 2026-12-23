import Foundation

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let control = KeyModifiers(rawValue: 1)
    public static let option = KeyModifiers(rawValue: 2)
    public static let shift = KeyModifiers(rawValue: 4)
    public static let command = KeyModifiers(rawValue: 8)

    static let named: [(KeyModifiers, String, String)] = [
        (.control, "ctrl", "⌃"), (.option, "opt", "⌥"), (.shift, "shift", "⇧"), (.command, "cmd", "⌘"),
    ]
}

/// A key press, stored in files as text such as "cmd+shift+z".
public struct KeyStroke: Hashable, Sendable {
    public var key: String
    public var modifiers: KeyModifiers

    public init(key: String, modifiers: KeyModifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// Virtual key codes that are the same on every keyboard layout.
    public static let namedKeyCodes: [String: UInt16] = [
        "return": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53, "forwarddelete": 117,
        "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
        "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]

    /// US layout codes, used only when the current layout can't be read.
    public static let usKeyCodes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
        "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
        "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31,
        "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
        ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
    ]

    public init?(_ text: String) {
        var parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let key = parts.popLast(), !key.isEmpty else { return nil }
        guard key.count == 1 || Self.namedKeyCodes[key] != nil else { return nil }
        var modifiers: KeyModifiers = []
        for part in parts {
            guard let match = KeyModifiers.named.first(where: { $0.1 == part }) else { return nil }
            modifiers.insert(match.0)
        }
        self.init(key: key, modifiers: modifiers)
    }

    public var text: String {
        (KeyModifiers.named.filter { modifiers.contains($0.0) }.map(\.1) + [key]).joined(separator: "+")
    }

    public var symbols: String {
        let special = ["return": "↩", "tab": "⇥", "space": "Space", "delete": "⌫", "escape": "⎋",
                       "left": "←", "right": "→", "up": "↑", "down": "↓"]
        return KeyModifiers.named.filter { modifiers.contains($0.0) }.map(\.2).joined()
            + (special[key] ?? key.uppercased())
    }
}

extension KeyStroke: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = KeyStroke(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown key \"\(text)\"")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
