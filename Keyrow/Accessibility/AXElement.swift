import AppKit
import ApplicationServices

/// Lightweight wrapper around AXUIElement.
struct AXElement: Hashable {
    let raw: AXUIElement

    init(_ raw: AXUIElement) { self.raw = raw }

    static func application(pid: pid_t) -> AXElement { AXElement(AXUIElementCreateApplication(pid)) }
    static let systemWide = AXElement(AXUIElementCreateSystemWide())

    func setTimeout(_ seconds: Float) { AXUIElementSetMessagingTimeout(raw, seconds) }

    func attribute<T>(_ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    func setAttribute(_ name: String, _ value: CFTypeRef) {
        AXUIElementSetAttributeValue(raw, name as CFString, value)
    }

    func elementAttribute(_ name: String) -> AXElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success, let v = value,
              CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXElement(v as! AXUIElement)
    }

    func elementsAttribute(_ name: String) -> [AXElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success,
              let arr = value as? [AXUIElement] else { return [] }
        return arr.map(AXElement.init)
    }

    /// Fetches several attributes with one IPC round trip. Missing attributes are `nil`.
    func attributes(_ names: [String]) -> [String: Any] {
        var values: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(raw, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &values)
        guard status == .success, let arr = values as? [Any] else { return [:] }
        var out: [String: Any] = [:]
        for (name, value) in zip(names, arr) {
            if CFGetTypeID(value as CFTypeRef) == AXValueGetTypeID() {
                let axv = value as! AXValue
                if AXValueGetType(axv) == .illegal || AXValueGetType(axv) == .axError { continue }
            }
            out[name] = value
        }
        return out
    }

    var role: String { attribute(kAXRoleAttribute) ?? "" }
    var subrole: String { attribute(kAXSubroleAttribute) ?? "" }
    var title: String { attribute(kAXTitleAttribute) ?? "" }
    var children: [AXElement] { elementsAttribute(kAXChildrenAttribute) }
    var windows: [AXElement] { elementsAttribute(kAXWindowsAttribute) }
    var pid: pid_t { var p: pid_t = 0; AXUIElementGetPid(raw, &p); return p }

    var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(raw, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }

    @discardableResult
    func perform(_ action: String) -> Bool {
        AXUIElementPerformAction(raw, action as CFString) == .success
    }

    /// Frame in Quartz (top-left origin) coordinates.
    var frame: CGRect? {
        let attrs = attributes([kAXPositionAttribute, kAXSizeAttribute])
        return AXElement.frame(from: attrs)
    }

    static func frame(from attrs: [String: Any]) -> CGRect? {
        guard let pv = attrs[kAXPositionAttribute], let sv = attrs[kAXSizeAttribute] else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(pv as! AXValue, .cgPoint, &point), AXValueGetValue(sv as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    static func == (lhs: AXElement, rhs: AXElement) -> Bool { CFEqual(lhs.raw, rhs.raw) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(raw)) }
}

/// Resolves the app that owns keyboard focus. NSWorkspace can briefly keep the previous app after a
/// yabai window / Space switch; the system-wide AX focused application follows the actual focus.
enum FrontApplication {
    static func preferredPID(focused: pid_t?, workspace: pid_t?) -> pid_t? {
        if let focused, focused > 0 { return focused }
        if let workspace, workspace > 0 { return workspace }
        return nil
    }

    private static func focusedPID() -> pid_t? {
        let system = AXElement.systemWide
        // Do not change the system-wide messaging timeout here: it is process-global, and the scan
        // queue may be using a longer timeout for child-element reads at this same moment.
        if let app = system.elementAttribute(kAXFocusedApplicationAttribute)?.pid, app > 0 { return app }
        if let window = system.elementAttribute(kAXFocusedWindowAttribute)?.pid, window > 0 { return window }
        return nil
    }

    /// The app whose windows scroll mode scans. An app that hid or closed its last window (WeChat's
    /// ⌘⇧W, ⌘W in Finder or Safari) keeps keyboard focus while another app's window is what shows
    /// on screen: scroll that one. `owners` are the visible regular windows' PIDs, front to back.
    static func windowOwnerPID(focused: pid_t, onScreen owners: [pid_t]) -> pid_t {
        owners.isEmpty || owners.contains(focused) ? focused : owners[0]
    }

    static func scrollTarget(for app: NSRunningApplication) -> NSRunningApplication {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var regular: [pid_t: Bool] = [:]
        let owners = ElementScanner.screenWindows().compactMap { w -> pid_t? in
            // Skip overlays (Keyrow, borders, bars) and slivers; keep the focused app's own windows.
            guard w.alpha > 0.01, w.pid != ownPID, w.frame.width > 40, w.frame.height > 40 else { return nil }
            if w.pid == app.processIdentifier { return w.pid }
            if regular[w.pid] == nil {
                regular[w.pid] = NSRunningApplication(processIdentifier: w.pid)?.activationPolicy == .regular
            }
            return regular[w.pid] == true ? w.pid : nil
        }
        let pid = windowOwnerPID(focused: app.processIdentifier, onScreen: owners)
        if pid == app.processIdentifier { return app }
        return NSRunningApplication(processIdentifier: pid) ?? app
    }

    static func current() -> NSRunningApplication? {
        let workspace = NSWorkspace.shared.frontmostApplication
        guard let pid = preferredPID(focused: focusedPID(), workspace: workspace?.processIdentifier) else { return nil }
        if workspace?.processIdentifier == pid { return workspace }
        return NSRunningApplication(processIdentifier: pid)
    }
}
