import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut. `keyCode == nil` means a modifier-only shortcut
/// (e.g. pressing and releasing ⌘⇧ with no other key).
struct Shortcut: Codable, Equatable {
    var keyCode: UInt16?
    var modifiers: UInt
    /// For modifier-only shortcuts: restrict to one physical modifier key
    /// (e.g. 54 = right ⌘, 55 = left ⌘). `nil` means either side.
    var modifierKeyCode: UInt16?

    static let relevantFlags: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    init(keyCode: UInt16?, flags: NSEvent.ModifierFlags, modifierKeyCode: UInt16? = nil) {
        self.keyCode = keyCode
        self.modifiers = flags.intersection(Self.relevantFlags).rawValue
        self.modifierKeyCode = keyCode == nil ? modifierKeyCode : nil
    }

    static let modifierKeyNames: [UInt16: String] = [
        54: "Right ⌘", 55: "Left ⌘", 56: "Left ⇧", 60: "Right ⇧",
        58: "Left ⌥", 61: "Right ⌥", 59: "Left ⌃", 62: "Right ⌃",
    ]

    /// Whether a modifier-only shortcut is satisfied by this modifier set, given the
    /// key code of the modifier key that was last pressed.
    func matchesModifierOnly(flags: NSEvent.ModifierFlags, modifierKeyCode code: UInt16) -> Bool {
        guard isModifierOnly, flags.intersection(Self.relevantFlags) == self.flags else { return false }
        return modifierKeyCode == nil || modifierKeyCode == code
    }

    var flags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.relevantFlags)
    }

    var isEmpty: Bool { keyCode == nil && flags.isEmpty }
    var isModifierOnly: Bool { keyCode == nil && !flags.isEmpty }

    func matches(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        guard let code = self.keyCode else { return false }
        return code == keyCode && flags.intersection(Self.relevantFlags) == self.flags
    }

    var displayString: String {
        if isModifierOnly, let code = modifierKeyCode, let name = Self.modifierKeyNames[code] { return name }
        var s = ""
        let f = flags
        if f.contains(.control) { s += "⌃" }
        if f.contains(.option) { s += "⌥" }
        if f.contains(.shift) { s += "⇧" }
        if f.contains(.command) { s += "⌘" }
        if let code = keyCode { s += Self.keyName(for: code) }
        return s
    }

    static func keyName(for keyCode: UInt16) -> String {
        let special: [Int: String] = [
            kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫",
            kVK_Escape: "⎋", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_DownArrow: "↓", kVK_UpArrow: "↑", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3",
            kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9",
            kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14",
            kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
            kVK_F20: "F20", kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_KeypadClear: "⌧",
        ]
        if let name = special[Int(keyCode)] { return name }
        return KeyboardLayout.character(for: keyCode, flags: [])?.uppercased() ?? "Key\(keyCode)"
    }
}

/// Translates virtual key codes to characters using the current keyboard layout.
enum KeyboardLayout {
    static func character(for keyCode: UInt16, flags: NSEvent.ModifierFlags) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layoutPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(layoutPtr).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        var carbonFlags: UInt32 = 0
        if flags.contains(.shift) { carbonFlags |= UInt32(shiftKey) }
        if flags.contains(.option) { carbonFlags |= UInt32(optionKey) }
        let status = data.withUnsafeBytes { buf -> OSStatus in
            guard let base = buf.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(base, keyCode, UInt16(kUCKeyActionDisplay), (carbonFlags >> 8) & 0xFF,
                                  UInt32(LMGetKbdType()), UInt32(kUCKeyTranslateNoDeadKeysBit),
                                  &deadKeyState, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }
}
