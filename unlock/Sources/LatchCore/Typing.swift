import Foundation

public enum Typing {
    /// One entry per visible character, so an accent or emoji is never split between key events.
    public static func keystrokes(for text: String) -> [[UInt16]] { text.map { Array($0.utf16) } }

    /// How many Delete presses clear what was typed in the password field since the Mac locked.
    public static func deletesNeeded(keyPresses: Int) -> Int { min(max(keyPresses, 0) + 1, 64) }
}
