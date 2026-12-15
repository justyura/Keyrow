import AppKit
import ApplicationServices

/// A clickable UI element found on screen.
struct Target {
    let element: AXElement
    /// Visible frame in Quartz coordinates (already clipped to its scroll area / window).
    let frame: CGRect
    let role: String
    let title: String
    let isTextInput: Bool
    var label: String = ""

    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

/// A scrollable region found on screen.
struct ScrollArea {
    let element: AXElement
    let frame: CGRect
    /// Front-to-back position of its window among the app's scanned windows (0 = focused / front).
    var windowRank = 0
    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

/// Ends a scan running on the scan queue that is no longer wanted (its mode was left or restarted),
/// so the next one does not wait behind it. Thread-safe.
final class ScanCancellation {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }
}

/// Walks the accessibility tree of an application and collects clickable elements
/// and scroll areas.
final class ElementScanner {
    private static let clickableRoles: Set<String> = [
        kAXButtonRole, "AXLink", kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole,
        kAXMenuButtonRole, kAXMenuItemRole, kAXMenuBarItemRole, kAXTextFieldRole, kAXTextAreaRole,
        kAXComboBoxRole, kAXSliderRole, kAXIncrementorRole, kAXDisclosureTriangleRole,
        kAXColorWellRole, kAXDockItemRole, kAXRowRole, kAXCellRole, "AXSwitch", "AXToggle",
        "AXTabButton", "AXSearchField", "AXDateField", "AXTimeField", "AXStepper", kAXTabGroupRole,
    ]
    /// Roles that are only clickable when they expose an AXPress action.
    private static let maybeClickableRoles: Set<String> = [
        kAXGroupRole, kAXStaticTextRole, kAXImageRole, kAXCellRole, kAXRowRole, kAXUnknownRole, "AXWebArea",
    ]
    private static let textInputRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"]
    private static let scrollRoles: Set<String> = [kAXScrollAreaRole, "AXWebArea"]
    /// Containers whose frame clips their descendants.
    private static let clippingRoles: Set<String> = [kAXScrollAreaRole, kAXWindowRole, kAXSheetRole, kAXDrawerRole, kAXTabGroupRole, "AXWebArea"]
    private static let skipRoles: Set<String> = [kAXMenuRole + "_never"] // placeholder, menus handled explicitly

    static let browserBundleIDs: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.canary", "com.google.Chrome.beta", "com.microsoft.edgemac",
        "com.brave.Browser", "com.vivaldi.Vivaldi", "company.thebrowser.Browser", "com.operasoftware.Opera",
        "org.chromium.Chromium", "com.apple.Safari", "org.mozilla.firefox", "app.zen-browser.zen",
    ]

    struct Options {
        var exhaustive = false
        var maxElements = 6000
        var maxDepth = 40
        var timeBudget: TimeInterval = 2.5
        /// Lets the caller end the scan early (the mode was left or restarted).
        var cancellation: ScanCancellation?
    }

    /// Messaging timeout for calls on the application element.
    private static let appTimeout: TimeInterval = 1.0
    /// Calls on the app that may time out before the scan treats the app as hung.
    static let hungAfterTimeouts = 2

    private let desktop: CGRect
    private let deadline: Date
    private let options: Options
    private var visited = 0
    private var appTimeouts = 0

    /// A hung (beachballing) app makes every call on it wait out the whole timeout, so the scan
    /// stops asking once that happened twice: about two seconds instead of ten.
    private var appHung: Bool { appTimeouts >= Self.hungAfterTimeouts }

    /// Out of time, cancelled, or the app is hung: make no more calls.
    private var shouldStop: Bool {
        appHung || Date() > deadline || options.cancellation?.isCancelled == true
    }

    init(options: Options) {
        self.options = options
        self.desktop = Geometry.quartzDesktop
        self.deadline = Date().addingTimeInterval(options.timeBudget)
    }

    // MARK: - Public entry points

    private func prepare(app: NSRunningApplication) -> AXElement {
        // Setting the timeout on the system-wide element applies it to every call this process makes.
        AXElement.systemWide.setTimeout(0.6)
        let appEl = AXElement.application(pid: app.processIdentifier)
        appEl.setTimeout(Float(Self.appTimeout))
        // Chromium / Electron apps only build a full accessibility tree when asked to.
        if !shouldStop {
            let asked = Date()
            let err = AXUIElementSetAttributeValue(appEl.raw, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            noteAppCall(err, asked: asked, pid: appEl.pid)
        }
        return appEl
    }

    /// Whether a failed AX call timed out rather than failing straight away: kAXErrorCannotComplete
    /// after waiting most of the messaging timeout, which is how a hung app answers every call.
    static func timedOut(_ err: AXError, elapsed: TimeInterval, timeout: TimeInterval) -> Bool {
        err == .cannotComplete && elapsed >= timeout * 0.8
    }

    private func noteAppCall(_ err: AXError, asked: Date, pid: pid_t) {
        guard Self.timedOut(err, elapsed: Date().timeIntervalSince(asked), timeout: Self.appTimeout) else { return }
        appTimeouts += 1
        if appTimeouts == Self.hungAfterTimeouts { Log.write("scan: pid \(pid) is not responding, giving up") }
    }

    /// One attribute of the application element; nil once the scan should stop, without asking.
    private func askApp(_ appEl: AXElement, _ attribute: String) -> CFTypeRef? {
        guard !shouldStop else { return nil }
        var value: CFTypeRef?
        let asked = Date()
        let err = AXUIElementCopyAttributeValue(appEl.raw, attribute as CFString, &value)
        noteAppCall(err, asked: asked, pid: appEl.pid)
        return err == .success ? value : nil
    }

    private static func element(_ value: CFTypeRef?) -> AXElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return AXElement(value as! AXUIElement)
    }

    private static func elements(_ value: CFTypeRef?) -> [AXElement] {
        (value as? [AXUIElement])?.map(AXElement.init) ?? []
    }

    func scanClickables(app: NSRunningApplication) -> [Target] {
        let appEl = prepare(app: app)
        var targets: [Target] = []
        let roots = windowRoots(of: appEl) + menuRoots(of: appEl)
        for root in roots {
            walk(root, attributes: Self.clickAttrs) { el, frame, role, attrs in
                if self.isClickable(role: role, attrs: attrs, element: el) {
                    let title = (attrs[kAXTitleAttribute] as? String) ?? (attrs[kAXDescriptionAttribute] as? String)
                        ?? (attrs[kAXValueAttribute] as? String) ?? ""
                    targets.append(Target(element: el, frame: frame, role: role, title: title,
                                          isTextInput: Self.textInputRoles.contains(role)))
                }
            }
        }
        return Self.dedupe(targets)
    }

    func scanScrollAreas(app: NSRunningApplication) -> [ScrollArea] {
        let appEl = prepare(app: app)
        var areas: [ScrollArea] = []
        let roots = windowRoots(of: appEl)
        for root in roots {
            walk(root, attributes: Self.scrollAttrs) { el, frame, role, attrs in
                var scrollable = Self.scrollRoles.contains(role)
                if !scrollable, role == kAXTableRole || role == kAXOutlineRole || role == kAXListRole {
                    // Tables with their own scroll bars.
                    scrollable = (attrs[kAXVerticalScrollBarAttribute] != nil) || (attrs[kAXHorizontalScrollBarAttribute] != nil)
                }
                if !scrollable, let classes = attrs["AXDOMClassList"] as? [String], Self.looksScrollable(classList: classes) {
                    // Chromium / Electron: overflow containers aren't exposed as AXScrollAreas,
                    // so fall back to the element's CSS class names.
                    scrollable = true
                }
                if scrollable, frame.width > 40, frame.height > 40 {
                    areas.append(ScrollArea(element: el, frame: frame, windowRank: root.rank))
                }
            }
        }
        // Apps that expose no window content to accessibility (WeChat 4, custom-drawn UIs) still
        // scroll with the wheel under the cursor: offer each visible window as one area. A hung app
        // or a cut-short scan says nothing about the content, so it keeps the empty result.
        if areas.isEmpty, !appHung, options.cancellation?.isCancelled != true {
            for root in roots {
                guard let frame = Self.windowFallbackFrame(clip: root.clip, occluders: root.occluders) else { continue }
                areas.append(ScrollArea(element: root.element, frame: frame, windowRank: root.rank))
            }
            if !areas.isEmpty { Log.write("scan: no scroll areas exposed; using \(areas.count) window(s) as the area") }
        }
        // Drop duplicates with the same frame (e.g. AXWebArea inside AXScrollArea).
        var seen = Set<String>()
        var out: [ScrollArea] = []
        for a in areas {
            let key = "\(Int(a.frame.minX)),\(Int(a.frame.minY)),\(Int(a.frame.width)),\(Int(a.frame.height))"
            if seen.insert(key).inserted { out.append(a) }
        }
        return Self.sortedForScrolling(out)
    }

    /// The part of a window used as its scroll area when none is exposed: its biggest visible piece,
    /// if that is big enough to hold scrollable content (not a small panel or a sliver).
    static func windowFallbackFrame(clip: CGRect, occluders: [CGRect]) -> CGRect? {
        guard let part = largestVisiblePart(of: clip, minus: occluders),
              part.width >= 200, part.height >= 150 else { return nil }
        return part
    }

    /// Front window first, then largest first: the default (index 0) is the front window's biggest
    /// area, never a bigger one in a window of the same app showing behind it.
    static func sortedForScrolling(_ areas: [ScrollArea]) -> [ScrollArea] {
        areas.sorted {
            if $0.windowRank != $1.windowRank { return $0.windowRank < $1.windowRank }
            return $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height
        }
    }

    // MARK: - Roots

    /// Where a walk starts: a window (or menu bar), the rect clipping it, and the frames of the
    /// windows stacked in front of it that hide part of it.
    private struct Root {
        let element: AXElement
        let clip: CGRect
        var occluders: [CGRect] = []
        /// Front-to-back position among the app's window roots (0 = focused / front).
        var rank = 0
    }

    /// A window at the normal window layer that is ordered in on the current Space. Covered windows
    /// (yabai stack members, windows behind a zoomed one) are ordered in too.
    struct ScreenWindow {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
        let alpha: Double
    }

    /// Layer-0 windows on screen, front to back, in Quartz coordinates.
    static func screenWindows() -> [ScreenWindow] {
        // NSDictionary keeps the CF array/dictionaries lazy; [[String: Any]] eagerly bridges every
        // key of every window before the layer-0 filter can discard most of them.
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [NSDictionary] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"] else { return nil }
            let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            return ScreenWindow(id: id, pid: pid, frame: CGRect(x: x, y: y, width: w, height: h), alpha: alpha)
        }
    }

    /// IDs on every Space, including off-screen windows. This distinguishes a known off-Space ID
    /// from an Electron AX ID that simply has no corresponding entry in the CG lists.
    private static func allWindowIDs() -> Set<CGWindowID> {
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [NSDictionary] else { return [] }
        return Set(list.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value })
    }

    /// `_AXUIElementGetWindow` (private, used by yabai and every window manager): the CGWindowID
    /// behind an AX window. Looked up at runtime so a future macOS without it only loses the
    /// stacked-window disambiguation instead of failing to launch.
    private static let axGetWindow: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil } // RTLD_DEFAULT
        return unsafeBitCast(sym, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
    }()

    private static func windowID(of window: AXElement) -> CGWindowID? {
        guard let fn = axGetWindow else { return nil }
        var id: CGWindowID = 0
        return fn(window.raw, &id) == .success && id != 0 ? id : nil
    }

    private static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    /// Matches an AX window to the current Space. A real CGWindowID is authoritative: if it exists
    /// on another Space, an identical frame must not steal the current window's identity (yabai often
    /// tiles both to the same frame). Electron's unknown-ID case falls back to one unique frame only
    /// for the window that also owns global AX focus; off-Space and background windows cannot use it.
    static func matchedWindowIndex(id: CGWindowID?, frame: CGRect, pid: pid_t,
                                   in screen: [ScreenWindow], claimed: Set<Int>,
                                   allIDs: () -> Set<CGWindowID>, isFocused: Bool) -> Int? {
        if let id {
            if let exact = screen.indices.first(where: { screen[$0].id == id && !claimed.contains($0) }) {
                return exact
            }
            if !isFocused || allIDs().contains(id) { return nil }
        } else if !isFocused {
            return nil
        }
        let candidates = screen.indices.filter {
            screen[$0].pid == pid && !claimed.contains($0) && sameFrame(screen[$0].frame, frame)
        }
        return candidates.count == 1 ? candidates[0] : nil
    }

    /// Frames of the windows in front of `windows[index]` (lower indices) that overlap `clip` and
    /// for which `hides` is true.
    static func occluders(of index: Int, clip: CGRect, in windows: [ScreenWindow], hides: (Int) -> Bool) -> [CGRect] {
        guard index > 0, index <= windows.count else { return [] }
        return (0..<index).compactMap { i in
            let f = windows[i].frame
            return f.intersects(clip) && hides(i) ? f : nil
        }
    }

    /// Pieces of `rect` that no rect in `occluders` covers. Unchanged (`[rect]`) when nothing overlaps
    /// it; otherwise pieces thinner than `minSide` (slivers left by frames that differ by a point or
    /// two, e.g. members of a yabai stack) are dropped. Empty when `rect` is entirely hidden.
    static func visibleParts(of rect: CGRect, minus occluders: [CGRect], minSide: CGFloat = 6) -> [CGRect] {
        var parts = [rect]
        var cut = false
        for o in occluders {
            var next: [CGRect] = []
            for p in parts {
                let i = p.intersection(o)
                if i.isNull || i.width <= 0 || i.height <= 0 { next.append(p); continue }
                cut = true
                // Full-width bands above and below the overlap, then the bits left and right of it.
                if i.minY > p.minY { next.append(CGRect(x: p.minX, y: p.minY, width: p.width, height: i.minY - p.minY)) }
                if i.maxY < p.maxY { next.append(CGRect(x: p.minX, y: i.maxY, width: p.width, height: p.maxY - i.maxY)) }
                if i.minX > p.minX { next.append(CGRect(x: p.minX, y: i.minY, width: i.minX - p.minX, height: i.height)) }
                if i.maxX < p.maxX { next.append(CGRect(x: i.maxX, y: i.minY, width: p.maxX - i.maxX, height: i.height)) }
            }
            parts = cut ? next.filter { $0.width >= minSide && $0.height >= minSide } : next
            if parts.isEmpty { break }
        }
        return parts
    }

    /// The biggest piece of `rect` left visible by `occluders` (where its label goes and a click lands),
    /// or nil when it is hidden.
    static func largestVisiblePart(of rect: CGRect, minus occluders: [CGRect]) -> CGRect? {
        visibleParts(of: rect, minus: occluders).max { $0.width * $0.height < $1.width * $1.height }
    }

    static func rootIsVisible(clip: CGRect, occluders: [CGRect]) -> Bool {
        occluders.isEmpty || !visibleParts(of: clip, minus: occluders).isEmpty
    }

    private func windowRoots(of appEl: AXElement) -> [Root] {
        guard !shouldStop else { return [] }
        let pid = appEl.pid
        var screen = Self.screenWindows()
        var allIDs: Set<CGWindowID>?
        var appOnScreen = screen.contains { $0.pid == pid }
        var focused = Self.element(askApp(appEl, kAXFocusedWindowAttribute))
        var windows = Self.elements(askApp(appEl, kAXWindowsAttribute))
        // Both APIs lag briefly behind a yabai Space switch, and Chromium builds its AX tree lazily.
        // Retry either missing half instead of letting one stale CG snapshot suppress every AX retry.
        var retries = 0
        while (!appOnScreen || windows.isEmpty), retries < 4, !shouldStop {
            usleep(120_000)
            retries += 1
            screen = Self.screenWindows()
            appOnScreen = screen.contains { $0.pid == pid }
            if windows.isEmpty { windows = Self.elements(askApp(appEl, kAXWindowsAttribute)) }
        }
        // AX calls above can take a while: match against what is on screen now, not the old snapshot.
        if !shouldStop {
            screen = Self.screenWindows()
            appOnScreen = screen.contains { $0.pid == pid }
        }
        guard appOnScreen else {
            Log.write("scan: no window roots for pid \(pid): ax=\(windows.count) appOnScreen=false matched=0 covered=[] retries=\(retries) stopped=\(shouldStop)")
            return []
        }
        var systemFocused = AXElement.systemWide.elementAttribute(kAXFocusedWindowAttribute)
        if let focused, let idx = windows.firstIndex(of: focused) {
            windows.remove(at: idx)
            windows.insert(focused, at: 0)
        }
        // Match each AX window to its entry in the on-screen list, whose order is the stacking order.
        // If every ID is stale, allow the window server one short second chance before reporting none.
        var claimed = Set<Int>()
        var found: [(element: AXElement, clip: CGRect, z: Int)] = []
        for attempt in 0...1 {
            if attempt > 0 {
                usleep(120_000)
                retries += 1
                screen = Self.screenWindows()
                allIDs = nil
                appOnScreen = screen.contains { $0.pid == pid }
                focused = Self.element(askApp(appEl, kAXFocusedWindowAttribute)) ?? focused
                systemFocused = AXElement.systemWide.elementAttribute(kAXFocusedWindowAttribute)
                claimed = []
                found = []
            }
            if !appOnScreen { break }
            for w in windows {
                if shouldStop { break } // a walk past the deadline would end at once anyway
                let attrs = w.attributes([kAXPositionAttribute, kAXSizeAttribute, kAXMinimizedAttribute])
                if let minimized = attrs[kAXMinimizedAttribute] as? Bool, minimized { continue }
                guard let frame = AXElement.frame(from: attrs) else { continue }
                // AX windows on another Space still report a frame. Without a current-screen match there
                // is no safe root to scan, even when this app has no other window on this Space.
                let globallyFocused = focused == w && systemFocused == w
                guard let z = Self.matchedWindowIndex(id: Self.windowID(of: w), frame: frame, pid: pid,
                                                      in: screen, claimed: claimed,
                                                      allIDs: {
                                                          if let cached = allIDs { return cached }
                                                          let loaded = Self.allWindowIDs()
                                                          allIDs = loaded
                                                          return loaded
                                                      },
                                                      isFocused: globallyFocused) else { continue }
                let clip = frame.intersection(desktop)
                if clip.isEmpty { continue }
                claimed.insert(z)
                found.append((w, clip, z))
            }
            if !found.isEmpty || shouldStop { break }
        }

        // What hides part of a window: its app's scanned windows and regular apps' windows in front
        // of it. Not the app's other windows (sheets, popups, tooltips: their content lives in a
        // scanned window's tree), nor windows of background tools (Keyrow's own effects, yabai,
        // border / bar daemons), which are transparent overlays.
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var regular: [pid_t: Bool] = [:]
        func hides(_ i: Int) -> Bool {
            let s = screen[i]
            if s.alpha <= 0.01 { return false }
            if s.pid == pid { return claimed.contains(i) }
            if s.pid == ownPID { return false }
            if let r = regular[s.pid] { return r }
            let r = NSRunningApplication(processIdentifier: s.pid)?.activationPolicy == .regular
            regular[s.pid] = r
            return r
        }
        var roots: [Root] = []
        var covered: [String] = []
        // Focused window first, then front to back.
        let isFocused = { (w: AXElement) in focused.map { $0 == w } ?? false }
        let ordered = found.sorted {
            if isFocused($0.element) != isFocused($1.element) { return isFocused($0.element) }
            return $0.z < $1.z
        }
        for (w, clip, z) in ordered {
            let occluders = Self.occluders(of: z, clip: clip, in: screen, hides: hides)
            // Entirely covered (a yabai stack member, a window behind a zoomed one): nothing to label.
            // Do not resurrect the focused root with its occluders cleared: that draws hidden UI.
            if !Self.rootIsVisible(clip: clip, occluders: occluders) {
                covered.append("z\(z) by " + (0..<z).filter { hides($0) && screen[$0].frame.intersects(clip) }.map { "pid\(screen[$0].pid)#\(screen[$0].id)" }.joined(separator: ","))
                continue
            }
            roots.append(Root(element: w, clip: clip, occluders: occluders, rank: roots.count))
        }
        if roots.isEmpty || !covered.isEmpty {
            Log.write("scan: no window roots for pid \(pid): ax=\(windows.count) appOnScreen=\(appOnScreen) matched=\(found.count) covered=[\(covered.joined(separator: "; "))] retries=\(retries) stopped=\(shouldStop)")
        }
        return roots
    }

    private func menuRoots(of appEl: AXElement) -> [Root] {
        var roots: [Root] = []
        if let menuBar = Self.element(askApp(appEl, kAXMenuBarAttribute)) { roots.append(Root(element: menuBar, clip: desktop)) }
        if let extras = Self.element(askApp(appEl, "AXExtrasMenuBar")) { roots.append(Root(element: extras, clip: desktop)) }
        return roots
    }

    // MARK: - Traversal

    /// Keep the single IPC round trip per node, but only serialize attributes this scan reads.
    private static let clickAttrs = [
        kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute,
        kAXEnabledAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
    ]
    private static let scrollAttrs = [
        kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute,
        kAXEnabledAttribute, kAXVerticalScrollBarAttribute, kAXHorizontalScrollBarAttribute, "AXDOMClassList",
    ]

    /// CSS class names that web apps commonly give overflow-scrolling containers
    /// (Tailwind `overflow-y-auto`, CodeMirror `cm-scroller`, generic `scrollable`, …).
    private static let scrollClassPattern = try! NSRegularExpression(
        pattern: "(^|-)overflow(-[xy])?-(auto|scroll)$|(^|[-_])scroll(er|able|-?container|-?area|-?view|-?content|-?region|-?wrapper)?$",
        options: [.caseInsensitive])

    static func looksScrollable(classList: [String]) -> Bool {
        classList.contains { cls in
            !cls.contains("bar") && scrollClassPattern.firstMatch(in: cls, range: NSRange(cls.startIndex..., in: cls)) != nil
        }
    }

    private typealias Visitor = (_ el: AXElement, _ frame: CGRect, _ role: String, _ attrs: [String: Any]) -> Void

    private func walk(_ root: Root, attributes names: [String], visitor: Visitor) {
        var queue: [(AXElement, CGRect, [CGRect], Int)] = [(root.element, root.clip, root.occluders, 0)]
        var head = 0
        while head < queue.count {
            let (el, clip, occluders, depth) = queue[head]
            head += 1
            visited += 1
            if visited > options.maxElements || shouldStop { return }

            let attrs = el.attributes(names)
            let role = (attrs[kAXRoleAttribute] as? String) ?? ""
            let rawFrame = AXElement.frame(from: attrs)
            var childClip = clip
            var childOccluders = occluders
            var visibleFrame: CGRect?

            if let f = rawFrame, f.width > 0, f.height > 0 {
                let v = f.intersection(clip)
                if v.isEmpty || v.width < 1 || v.height < 1 { continue } // fully clipped: prune subtree
                visibleFrame = v
                if Self.clippingRoles.contains(role) { childClip = v }
            }

            if role == kAXMenuRole {
                // Closed menus still exist in the tree; only descend into ones that are on screen.
                guard let f = rawFrame, f.width > 0, f.height > 0, f.intersects(desktop) else { continue }
                childClip = f.intersection(desktop)
                childOccluders = [] // an open menu floats above every window
            } else if !occluders.isEmpty, let v = visibleFrame {
                // Behind a window in front: label (and click) only the part that shows.
                visibleFrame = Self.largestVisiblePart(of: v, minus: occluders)
                if Self.clippingRoles.contains(role) {
                    // Its descendants only show inside it.
                    if visibleFrame == nil { continue } // hidden: prune subtree
                    childOccluders = occluders.filter { $0.intersects(childClip) }
                }
            }

            // Chromium reports elements scrolled out of view as 1pt slivers at the scroller's edge: traverse, never label.
            if let v = visibleFrame, v.width >= 3, v.height >= 3 {
                if let enabled = attrs[kAXEnabledAttribute] as? Bool, !enabled, role != kAXMenuBarItemRole {
                    // Disabled control: still traverse (may contain enabled children), but don't label.
                } else {
                    visitor(el, v, role, attrs)
                }
            }

            if depth >= options.maxDepth { continue }
            if let kids = attrs[kAXChildrenAttribute] as? [AXUIElement] {
                for k in kids { queue.append((AXElement(k), childClip, childOccluders, depth + 1)) }
            }
        }
    }

    private func isClickable(role: String, attrs: [String: Any], element: AXElement) -> Bool {
        if Self.clickableRoles.contains(role) {
            if role == kAXCellRole || role == kAXRowRole || role == kAXTabGroupRole {
                return options.exhaustive || role == kAXRowRole
            }
            return true
        }
        if role == kAXStaticTextRole && !options.exhaustive { return false }
        if Self.maybeClickableRoles.contains(role), options.exhaustive || role == kAXImageRole {
            // Large pressable containers (sidebars, panes) are almost never what the user wants.
            if let f = AXElement.frame(from: attrs), f.width * f.height > 160_000 { return false }
            return element.actions.contains(kAXPressAction)
        }
        return false
    }

    /// Removes targets that (almost) coincide with an earlier one, e.g. a row, the link inside it
    /// and the button inside the link. Earlier targets (parents) win.
    private static func dedupe(_ targets: [Target]) -> [Target] {
        var out: [Target] = []
        // Bucket by 64pt grid cells to keep the overlap check near-linear.
        var buckets: [Int: [Int]] = [:]
        func cells(_ r: CGRect) -> [Int] {
            var keys: [Int] = []
            let x0 = Int(floor(r.minX / 64)), x1 = Int(floor(r.maxX / 64))
            let y0 = Int(floor(r.minY / 64)), y1 = Int(floor(r.maxY / 64))
            if (x1 - x0 + 1) * (y1 - y0 + 1) > 64 { return [] } // huge element: never deduped against
            for x in x0...x1 { for y in y0...y1 { keys.append(x &* 73856093 ^ y &* 19349663) } }
            return keys
        }
        for t in targets {
            let ks = cells(t.frame)
            var duplicate = false
            var checked = Set<Int>()
            outer: for k in ks {
                for idx in buckets[k] ?? [] where checked.insert(idx).inserted {
                    let o = out[idx].frame
                    let inter = o.intersection(t.frame)
                    if inter.isEmpty { continue }
                    let a = inter.width * inter.height
                    let union = o.width * o.height + t.frame.width * t.frame.height - a
                    let smaller = min(o.width * o.height, t.frame.width * t.frame.height)
                    // Same box, or a link/text that spans most of its row (not a small button inside a wide header).
                    let widthRatio = min(o.width, t.frame.width) / max(o.width, t.frame.width)
                    if a / union > 0.6 || (a / smaller > 0.9 && abs(o.midY - t.frame.midY) < 6 && t.frame.height < 60 && widthRatio > 0.5) {
                        duplicate = true
                        break outer
                    }
                }
            }
            if duplicate { continue }
            let i = out.count
            out.append(t)
            for k in ks { buckets[k, default: []].append(i) }
        }
        return out
    }
}
