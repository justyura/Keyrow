import AppKit

enum ClickKind {
    case left, right, middle, double, hover
}

/// Synthesises mouse events with CGEvent.
enum MouseSimulator {
    private static let source = CGEventSource(stateID: .hidSystemState)
    /// Tag carried by every event Keyrow synthesises, so our own monitors can ignore them.
    static let eventTag: Int64 = 0x4B52 // "KR"

    static func isSynthesized(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == eventTag
    }

    private static func post(_ e: CGEvent) {
        e.setIntegerValueField(.eventSourceUserData, value: eventTag)
        e.post(tap: .cghidEventTap)
    }

    static func move(to p: CGPoint) {
        if let e = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left) { post(e) }
    }

    static func click(_ kind: ClickKind, at p: CGPoint, flags: CGEventFlags = []) {
        move(to: p)
        usleep(20_000)
        switch kind {
        case .hover:
            return
        case .left:
            press(.left, down: .leftMouseDown, up: .leftMouseUp, at: p, clicks: 1, flags: flags)
        case .double:
            press(.left, down: .leftMouseDown, up: .leftMouseUp, at: p, clicks: 1, flags: flags)
            press(.left, down: .leftMouseDown, up: .leftMouseUp, at: p, clicks: 2, flags: flags)
        case .right:
            press(.right, down: .rightMouseDown, up: .rightMouseUp, at: p, clicks: 1, flags: flags)
        case .middle:
            press(.center, down: .otherMouseDown, up: .otherMouseUp, at: p, clicks: 1, flags: flags)
        }
    }

    private static func press(_ button: CGMouseButton, down: CGEventType, up: CGEventType, at p: CGPoint, clicks: Int64, flags: CGEventFlags) {
        guard let d = CGEvent(mouseEventSource: source, mouseType: down, mouseCursorPosition: p, mouseButton: button),
              let u = CGEvent(mouseEventSource: source, mouseType: up, mouseCursorPosition: p, mouseButton: button) else { return }
        d.setIntegerValueField(.mouseEventClickState, value: clicks)
        u.setIntegerValueField(.mouseEventClickState, value: clicks)
        d.flags = flags
        u.flags = flags
        post(d)
        usleep(15_000)
        post(u)
    }

    /// Scrolls by pixel deltas at the current cursor location (positive dy scrolls content up, i.e. shows earlier content).
    static func scroll(dx: Int32, dy: Int32) {
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) else { return }
        post(e)
    }
}
