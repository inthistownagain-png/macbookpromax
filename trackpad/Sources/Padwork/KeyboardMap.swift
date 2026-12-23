import Carbon.HIToolbox
import Foundation
import PadCore

/// Finds which physical key types a character on the current keyboard layout,
/// so that ⌘Z is also ⌘Z on a French or German keyboard.
struct KeyboardMap {
    struct Key { let code: UInt16; let needsShift: Bool }

    private var keys: [String: Key] = [:]
    private var names: [UInt16: String] = [:]

    static func current() -> KeyboardMap {
        var map = KeyboardMap()
        if let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
           let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
            data.withUnsafeBytes { bytes in
                guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
                for shift in [false, true] {
                    // Codes from 65 up are the keypad and named keys.
                    for code in UInt16(0)...50 where code != 36 && code != 48 && code != 49 {
                        guard let text = character(layout, code, shift: shift) else { continue }
                        if map.keys[text] == nil { map.keys[text] = Key(code: code, needsShift: shift) }
                        if !shift { map.names[code] = text }
                    }
                }
            }
        }
        for (name, code) in KeyStroke.namedKeyCodes { map.names[code] = name }
        return map
    }

    private static func character(_ layout: UnsafePointer<UCKeyboardLayout>, _ code: UInt16, shift: Bool) -> String? {
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), shift ? 2 : 0,
                                    UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                    &deadKeys, characters.count, &length, &characters)
        guard status == noErr, length == 1 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length).lowercased()
        return text.count == 1 && text.unicodeScalars.allSatisfy { $0.value > 32 && $0.value != 127 } ? text : nil
    }

    func key(for name: String) -> Key? {
        if let code = KeyStroke.namedKeyCodes[name] { return Key(code: code, needsShift: false) }
        return keys[name] ?? KeyStroke.usKeyCodes[name].map { Key(code: $0, needsShift: false) }
    }

    func name(for code: UInt16) -> String? { names[code] }
}
