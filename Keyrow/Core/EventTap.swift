import AppKit
import Carbon.HIToolbox

/// A normalised keyboard event extracted from a CGEvent. Unicode extraction is lazy: idle shortcuts,
/// keyUp and flagsChanged only pay for the numeric metadata, not two strings and a CGEvent copy.
final class KeyEvent {
    let keyCode: UInt16
    let flags: NSEvent.ModifierFlags
    let isRepeat: Bool
    let type: CGEventType
    private let event: CGEvent?
    private let providedCharacters: String?
    private let providedPlainCharacters: String?

    /// Characters as typed (modifiers applied), extracted at most once.
    lazy var characters: String = {
        if let providedCharacters { return providedCharacters }
        guard let event else { return "" }
        return KeyEvent.string(from: event)
    }()
    /// Characters produced with all modifiers stripped (e.g. "a" even when ⇧ is held).
    lazy var plainCharacters: String = {
        if let providedPlainCharacters { return providedPlainCharacters }
        if let copy = event?.copy() {
            copy.flags = []
            return KeyEvent.string(from: copy)
        }
        return characters
    }()
    lazy var plainUppercased: String = plainCharacters.uppercased()

    init(keyCode: UInt16, flags: NSEvent.ModifierFlags, isRepeat: Bool, type: CGEventType, plainCharacters: String, characters: String) {
        self.keyCode = keyCode; self.flags = flags; self.isRepeat = isRepeat; self.type = type
        event = nil
        providedCharacters = characters
        providedPlainCharacters = plainCharacters
    }

    init(event: CGEvent, type: CGEventType) {
        self.type = type
        self.event = event
        providedCharacters = nil
        providedPlainCharacters = nil
        keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        flags = KeyEvent.modifierFlags(from: event.flags)
        isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    }

    private static func string(from event: CGEvent) -> String {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &chars)
        return String(utf16CodeUnits: chars, count: length)
    }

    static func modifierFlags(from cg: CGEventFlags) -> NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if cg.contains(.maskCommand) { f.insert(.command) }
        if cg.contains(.maskAlternate) { f.insert(.option) }
        if cg.contains(.maskControl) { f.insert(.control) }
        if cg.contains(.maskShift) { f.insert(.shift) }
        return f
    }
}

/// Thin wrapper around a session-level CGEventTap for keyboard events.
/// The handler returns `true` to swallow the event, `false` to pass it on.
final class EventTap {
    typealias Handler = (CGEvent, CGEventType) -> Bool

    private var port: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    var handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var isRunning: Bool { port != nil }

    @discardableResult
    func start() -> Bool {
        guard port == nil else { return true }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue()
                return tap.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            Log.write("failed to create event tap (accessibility permission missing?)")
            return false
        }
        self.port = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CFMachPortInvalidate(port)
        self.port = nil
        runLoopSource = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Log.write("event tap was disabled (\(type == .tapDisabledByTimeout ? "timeout" : "user input")), re-enabling")
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        return handler(event, type) ? nil : Unmanaged.passUnretained(event)
    }
}
