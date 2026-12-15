import AppKit
import Carbon.HIToolbox
import QuartzCore

/// State machine driving clicking, search and scrolling modes.
final class ModeController {
    enum Mode { case idle, clicking, search, scrolling }

    private(set) var mode: Mode = .idle
    private let overlay = OverlayController()
    private let settings = Settings.shared
    private let scanQueue = DispatchQueue(label: "com.yura.keyrow.scan", qos: .userInteractive)
    private var generation = 0
    /// Changes on every external App / Space transition, even while idle, so delayed clicks cannot
    /// survive a context switch after their mode has already deactivated.
    private var contextRevision = 0
    private var contextWork: DispatchWorkItem?
    private var contextIncludesSpace = false
    /// Ends the mode's scans when it is left or restarted, so a slow one (a hung app) does not hold
    /// up the serial scan queue for the next activation.
    private var scanCancel: ScanCancellation?
    /// The activation scan has not returned yet.
    private var scanning = false
    /// The app the scan reads. In scroll mode this can differ from the app with keyboard focus
    /// (`focusedPID`) when that app has no window on screen.
    private var currentApp: NSRunningApplication?
    /// The app with keyboard focus when the mode started: focus changes are judged against this.
    private var focusedPID: pid_t?
    private var current = EffectiveSettings(smoothScrolling: true, scrollSpeed: 3, dashSpeed: 6, exhaustiveLabels: nil)

    // Clicking / search state
    private var targets: [Target] = []
    private var typed = ""
    private var query = ""
    private var searchMatches: [Target] = []
    private var searchSelection = 0

    // Scroll state
    private var scrollAreas: [ScrollArea] = []
    private var activeScroll = 0
    private var pendingG = false
    private var heldScrollKeys: [UInt16: CGVector] = [:]   // keyCode → unit direction
    private var dashHeld = false
    private var scrollTimer: DispatchSourceTimer?
    private var velocity = CGVector.zero          // current, px/s
    private var targetVelocity = CGVector.zero
    private var animRemaining = CGVector.zero     // distance still to travel for commands (half page…)
    private var fracX: CGFloat = 0, fracY: CGFloat = 0
    private var lastTick: CFTimeInterval = 0
    private var rescanWork: DispatchWorkItem?

    var isActive: Bool { mode != .idle }

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.contextRevision += 1
            if self.isActive { self.scheduleContextChange() }
        }
        // A Space switch does not activate a different app when both Spaces show the same app.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.contextRevision += 1
            if self.isActive { self.scheduleContextChange(spaceChanged: true) }
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            if MouseSimulator.isSynthesized(event) { return }
            self?.contextRevision += 1
            self?.handleExternalInterruption()
        }
    }

    private func handleExternalInterruption() {
        guard isActive else { return }
        if mode == .scrolling && !settings.autoDeactivation { return }
        Log.write("deactivate: mouse click")
        deactivate()
    }

    /// Coalesce App and Space notifications, which often arrive in a different order from the actual
    /// yabai switch. A new explicit activation cancels this work; a stale App-only notification then
    /// cannot restart a scan that is already attached to the right app.
    private func scheduleContextChange(spaceChanged: Bool = false) {
        contextIncludesSpace = contextIncludesSpace || spaceChanged
        contextWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            let includesSpace = self.contextIncludesSpace
            self.contextIncludesSpace = false
            self.contextWork = nil
            let front = FrontApplication.current()
            if includesSpace || front?.processIdentifier != self.focusedPID {
                self.handleContextChange()
            }
        }
        contextWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    /// App / Space changes invalidate the source window independently of the mouse auto-deactivation
    /// setting. Keeping scroll mode alive means scanning the new context, never keeping old labels.
    private func handleContextChange() {
        guard isActive else { return }
        let interruptedMode = mode
        if interruptedMode == .scrolling && !settings.autoDeactivation {
            Log.write("\(interruptedMode): front App / Space changed; restarting the scan")
            activate(interruptedMode)
        } else {
            Log.write("deactivate: App / Space changed")
            deactivate()
        }
    }

    /// Every asynchronous result passes through here before it can reach the overlay.
    private func validateScanFocus() -> Bool {
        let front = FrontApplication.current()
        if let pid = focusedPID, let front, pid == front.processIdentifier { return true }
        Log.write("scan: discard results for \(currentApp?.bundleIdentifier ?? "?"); focused App is \(front?.bundleIdentifier ?? "?")")
        handleContextChange()
        return false
    }

    // MARK: - Activation

    /// A second trigger within `toggleGrace` (the same shortcut seen by Keyrow and skhd, or a key
    /// bounce) must not immediately turn the mode off again.
    private var activatedAt: [Mode: Date] = [:]
    static let toggleGrace: TimeInterval = 0.4

    func toggleClicking() { toggle(.clicking) }
    func toggleSearch() { toggle(.search) }
    func toggleScrolling() { toggle(.scrolling) }

    private func toggle(_ newMode: Mode) {
        if mode == newMode {
            let started = activatedAt[newMode] ?? .distantPast
            if Date().timeIntervalSince(started) < Self.toggleGrace {
                Log.write("\(newMode): ignored a second toggle \(Int(Date().timeIntervalSince(started) * 1000)) ms after activation")
                return
            }
            deactivate()
        } else {
            activatedAt[newMode] = Date()
            activate(newMode)
        }
    }

    private func activate(_ newMode: Mode) {
        contextWork?.cancel(); contextWork = nil; contextIncludesSpace = false
        guard let focusedApp = FrontApplication.current() else {
            if isActive { deactivate() }
            return
        }
        let app = newMode == .scrolling ? FrontApplication.scrollTarget(for: focusedApp) : focusedApp
        if isActive { overlay.hide() }
        // Switching straight from scrolling (e.g. a clicking tap while J is held or the page still
        // coasts): stop the scroll engine so nothing moves under the new mode's labels.
        stopScrolling()
        rescanWork?.cancel(); rescanWork = nil
        scanCancel?.cancel()
        let cancel = ScanCancellation()
        scanCancel = cancel
        scanning = true
        mode = newMode
        currentApp = app
        focusedPID = focusedApp.processIdentifier
        generation += 1
        let gen = generation
        typed = ""; query = ""; searchMatches = []; searchSelection = 0; pendingG = false
        targets = []; scrollAreas = []

        current = settings.effective(for: app)
        var opts = ElementScanner.Options()
        let isBrowser = ElementScanner.browserBundleIDs.contains(app.bundleIdentifier ?? "")
        opts.exhaustive = current.exhaustiveLabels ?? (isBrowser ? settings.exhaustiveBrowserLabels : true)
        if !isBrowser { opts.maxElements = 4000 }
        opts.cancellation = cancel

        // A slow scan (a busy or hung app) leaves the mode on and taking keys with nothing drawn:
        // say so. Scans normally take 100–200 ms, so this does not flash.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, gen == self.generation, self.scanning else { return }
            switch self.mode {
            case .clicking: self.refreshClickOverlay()
            case .search: self.updateSearch()
            case .scrolling: self.overlay.show(self.baseState(status: L("Scanning…")))
            case .idle: break
            }
        }

        let started = Date()
        Log.write("activate \(newMode) for \(app.bundleIdentifier ?? "?")"
                  + (app == focusedApp ? "" : " (focused \(focusedApp.bundleIdentifier ?? "?") shows no window)"))
        if newMode == .scrolling {
            scanQueue.async { [weak self] in
                let areas = ElementScanner(options: opts).scanScrollAreas(app: app)
                Log.write("found \(areas.count) scroll areas in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
                DispatchQueue.main.async { self?.finishScrollScan(areas, gen: gen) }
            }
        } else {
            scanQueue.async { [weak self] in
                let found = ElementScanner(options: opts).scanClickables(app: app)
                Log.write("found \(found.count) targets in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
                DispatchQueue.main.async { self?.finishClickScan(found, gen: gen) }
            }
        }
    }

    func deactivate() {
        generation += 1
        contextWork?.cancel(); contextWork = nil; contextIncludesSpace = false
        scanCancel?.cancel(); scanCancel = nil
        scanning = false
        mode = .idle
        overlay.hide()
        targets = []
        scrollAreas = []
        stopScrolling()
        rescanWork?.cancel(); rescanWork = nil
    }

    private func finishClickScan(_ found: [Target], gen: Int) {
        guard gen == generation, mode == .clicking || mode == .search else { return }
        guard validateScanFocus() else { return }
        scanning = false
        if found.isEmpty {
            SoundPlayer.warning()
            overlay.show(baseState(status: L("No clickable elements found")))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                if self?.generation == gen { self?.deactivate() }
            }
            return
        }
        targets = assignLabels(sortedByPosition(found))
        if mode == .search { updateSearch() } else { refreshClickOverlay() }
    }

    private func finishScrollScan(_ areas: [ScrollArea], gen: Int) {
        guard gen == generation, mode == .scrolling else { return }
        guard validateScanFocus() else { return }
        scanning = false
        if areas.isEmpty {
            SoundPlayer.warning()
            overlay.show(baseState(status: L("No scroll areas found")))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                if self?.generation == gen { self?.deactivate() }
            }
            return
        }
        scrollAreas = areas
        // Default to the biggest area (areas are sorted largest first); numbers / Tab pick the others.
        selectScrollArea(0, moveMouse: true)
    }

    /// The smallest of `frames` containing `point`: the pane under the cursor rather than the
    /// window-sized web / scroll area around it (`frames` come largest first). nil if none does.
    static func innermostIndex(containing point: CGPoint, in frames: [CGRect]) -> Int? {
        frames.indices.filter { frames[$0].contains(point) }
            .min { frames[$0].width * frames[$0].height < frames[$1].width * frames[$1].height }
    }

    // MARK: - Helpers

    private func baseState(status: String? = nil) -> OverlayState {
        var s = OverlayState()
        s.theme = settings.theme
        s.fontSize = CGFloat(settings.labelSize)
        s.labelOpacity = CGFloat(settings.labelOpacity)
        s.labelBorder = settings.labelBorder
        s.labelPosition = settings.labelPosition
        s.statusText = status
        return s
    }

    private func sortedByPosition(_ ts: [Target]) -> [Target] {
        ts.sorted {
            let a = $0.frame, b = $1.frame
            let ra = (a.minY / 16).rounded(), rb = (b.minY / 16).rounded()
            return ra != rb ? ra < rb : a.minX < b.minX
        }
    }

    private func assignLabels(_ ts: [Target]) -> [Target] {
        let labels = LabelGenerator.labels(count: ts.count, alphabet: settings.labelAlphabet)
        var out = ts
        for i in out.indices { out[i].label = labels[i] }
        return out
    }

    private func refreshClickOverlay(matches: [Target]? = nil) {
        var s = baseState(status: scanning ? L("Scanning…") : nil)
        let visibleTargets = matches ?? targets.filter { $0.label.hasPrefix(typed) }
        s.labels = visibleTargets.map { t in
            LabelItem(frame: t.frame, label: t.label, typedCount: typed.count, outline: !typed.isEmpty)
        }
        overlay.show(s)
    }

    // MARK: - Key handling

    /// Returns `true` if the event was consumed.
    func handle(_ key: KeyEvent) -> Bool {
        guard isActive else { return false }
        if key.type == .flagsChanged {
            if mode == .scrolling { dashHeld = key.flags.contains(.shift); updateTargetVelocity() }
            return false
        }
        if key.type == .keyUp {
            if mode == .scrolling, heldScrollKeys.removeValue(forKey: key.keyCode) != nil { updateTargetVelocity() }
            return true
        }
        // Key repeat drives discrete (non-smooth) scrolling; everything else ignores it.
        if key.isRepeat && !(mode == .scrolling && !current.smoothScrolling) { return true }
        if shouldPassThrough(key) {
            // A system / skhd / app hotkey (e.g. ⌥1 to switch windows): leave the mode and let it through.
            Log.write("deactivate: pass-through key \(key.keyCode) flags=\(key.flags.rawValue)")
            deactivate()
            return false
        }
        switch mode {
        case .clicking: handleClickingKey(key)
        case .search: handleSearchKey(key)
        case .scrolling: handleScrollKey(key)
        case .idle: return false
        }
        return true
    }

    /// Key combos with ⌘ / ⌥ / ⌃ that don't mean anything to the active mode are not ours to swallow.
    private func shouldPassThrough(_ key: KeyEvent) -> Bool {
        Self.passesThrough(key, mode: mode, labelAlphabet: settings.labelAlphabet, typed: typed, query: query)
    }

    static func passesThrough(_ key: KeyEvent, mode: Mode, labelAlphabet: [Character], typed: String, query: String) -> Bool {
        let mods = key.flags.intersection([.command, .option, .control])
        guard !mods.isEmpty else { return false }
        if key.keyCode == UInt16(kVK_Escape) { return false }
        // ⌘ / ⌥ / ⌃ + Return = double / middle click / hover on the chosen target, once there is one.
        let isReturn = key.keyCode == UInt16(kVK_Return) || key.keyCode == UInt16(kVK_ANSI_KeypadEnter)
        switch mode {
        case .clicking:
            if isReturn { return typed.isEmpty }
            // ⌘ / ⌥ / ⌃ + label character = double / middle click / hover; ⌘⌫ etc. are not.
            guard let ch = key.plainUppercased.first, labelAlphabet.contains(ch) else { return true }
            return false
        case .search:
            if isReturn { return query.trimmingCharacters(in: .whitespaces).isEmpty }
            // ⌃N / ⌃P move the selection; everything else with modifiers is a hotkey.
            if mods == [.control], ["N", "P"].contains(key.plainUppercased) { return false }
            return true
        case .scrolling:
            return true
        case .idle:
            return false
        }
    }

    private func handleClickingKey(_ key: KeyEvent) {
        switch Int(key.keyCode) {
        case kVK_Escape:
            deactivate()
        case kVK_Delete:
            if !typed.isEmpty { typed.removeLast() }
            refreshClickOverlay()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            let matches = targets.filter { $0.label.hasPrefix(typed) }
            if let t = matches.first(where: { $0.label == typed }) ?? (matches.count == 1 ? matches.first : nil) {
                perform(target: t, flags: key.flags)
            } else {
                SoundPlayer.warning()
            }
        default:
            guard let ch = key.plainUppercased.first, settings.labelAlphabet.contains(ch) else { return }
            let candidate = typed + String(ch)
            let matches = targets.filter { $0.label.hasPrefix(candidate) }
            if matches.isEmpty {
                SoundPlayer.warning()
                typed = ""
                refreshClickOverlay()
                return
            }
            typed = candidate
            if matches.count == 1, matches[0].label == typed {
                if settings.autoClick { perform(target: matches[0], flags: key.flags); return }
            }
            refreshClickOverlay(matches: matches)
        }
    }

    private func clickKind(for flags: NSEvent.ModifierFlags) -> ClickKind {
        if flags.contains(.control) { return .hover }
        if flags.contains(.shift) { return .right }
        if flags.contains(.command) { return .double }
        if flags.contains(.option) { return .middle }
        return .left
    }

    private func perform(target: Target, flags: NSEvent.ModifierFlags, labelText: String? = nil) {
        let kind = clickKind(for: flags)
        // Click where the label was drawn, not the element's centre, so what you see is what gets clicked.
        let point = LabelLayout.clickPoint(for: target.frame, label: labelText ?? target.label, fontSize: CGFloat(settings.labelSize))
        let chain = settings.chainClicks && kind != .hover && !target.isTextInput
        let app = currentApp
        let clickContext = contextRevision
        deactivate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self, self.contextRevision == clickContext, let app,
                  FrontApplication.current()?.processIdentifier == app.processIdentifier else {
                Log.write("click: cancelled because the front App / Space changed")
                return
            }
            MouseSimulator.click(kind, at: point)
            if kind != .hover { SoundPlayer.click() }
            if chain, FrontApplication.current()?.processIdentifier == app.processIdentifier {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    guard let self, self.contextRevision == clickContext,
                          FrontApplication.current()?.processIdentifier == app.processIdentifier else { return }
                    self.activate(.clicking)
                }
            }
        }
    }

    // MARK: Search

    private func handleSearchKey(_ key: KeyEvent) {
        switch Int(key.keyCode) {
        case kVK_Escape:
            deactivate()
        case kVK_Delete:
            if !query.isEmpty { query.removeLast() }
            searchSelection = 0
            updateSearch()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if searchMatches.indices.contains(searchSelection) {
                let t = searchMatches[searchSelection]
                perform(target: t, flags: key.flags.subtracting(.shift), labelText: searchLabel(t, index: searchSelection))
            } else {
                SoundPlayer.warning()
            }
        case kVK_DownArrow, kVK_Tab where !key.flags.contains(.shift):
            if !searchMatches.isEmpty { searchSelection = (searchSelection + 1) % searchMatches.count; updateSearch() }
        case kVK_UpArrow, kVK_Tab:
            if !searchMatches.isEmpty { searchSelection = (searchSelection - 1 + searchMatches.count) % searchMatches.count; updateSearch() }
        default:
            if key.flags.contains(.control) {
                if key.plainUppercased == "N" { handleSearchKey(KeyEventStub.down) } else if key.plainUppercased == "P" { handleSearchKey(KeyEventStub.up) }
                return
            }
            guard !key.flags.contains(.command), let ch = key.characters.first, !ch.isNewline, ch.isLetter || ch.isNumber || ch.isPunctuation || ch.isSymbol || ch == " " else { return }
            // Once letters are typed, a digit picks that numbered match instead of searching for it.
            if let n = ch.wholeNumberValue, let pick = Self.numberedPick(digit: n, query: query, matchCount: searchMatches.count) {
                let t = searchMatches[pick]
                perform(target: t, flags: key.flags.subtracting(.shift), labelText: searchLabel(t, index: pick))
                return
            }
            query.append(ch)
            searchSelection = 0
            updateSearch()
        }
    }

    /// The first matches carry a number (1–9) once a query is typed: that digit clicks them.
    static let numberedMatches = 9

    private func searchLabel(_ t: Target, index: Int) -> String {
        let name = t.title.isEmpty ? t.role : String(t.title.prefix(40))
        let numbered = !query.trimmingCharacters(in: .whitespaces).isEmpty && index < Self.numberedMatches
        return numbered ? "\(index + 1) \(name)" : name
    }

    /// The match a typed digit picks, or nil when the digit belongs in the query: before any letter
    /// is typed (searching for "2026"), or when there is no match with that number.
    static func numberedPick(digit: Int, query: String, matchCount: Int) -> Int? {
        guard (1...numberedMatches).contains(digit), query.contains(where: \.isLetter) else { return nil }
        return digit <= matchCount ? digit - 1 : nil
    }

    /// How well `title` matches `query` (lower is better): exact, prefix, start of a word, anywhere.
    /// nil when it does not contain the query.
    static func searchRank(title: String, query: String) -> Int? {
        let t = title.lowercased(), q = query.lowercased()
        guard !q.isEmpty, let r = t.range(of: q) else { return nil }
        if t == q { return 0 }
        if r.lowerBound == t.startIndex { return 1 }
        let wordStart = t.ranges(of: q).contains { r in
            let before = t[t.index(before: r.lowerBound)]
            return !(before.isLetter || before.isNumber)
        }
        return wordStart ? 2 : 3
    }

    private func updateSearch() {
        guard !targets.isEmpty else {
            var s = baseState(status: L("Scanning…"))
            s.searchQuery = query
            overlay.show(s)
            return
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            searchMatches = settings.hideLabelsBeforeSearch ? [] : targets
        } else {
            // Best match first; equal ranks keep the on-screen order (top-left first).
            searchMatches = targets.enumerated()
                .compactMap { i, t in Self.searchRank(title: t.title, query: q).map { (rank: $0, i: i, t: t) } }
                .sorted { ($0.rank, $0.i) < ($1.rank, $1.i) }
                .map(\.t)
        }
        var s = baseState()
        s.searchQuery = query
        s.labels = searchMatches.enumerated().map { i, t in
            let selected = i == searchSelection && !q.isEmpty
            return LabelItem(frame: t.frame, label: searchLabel(t, index: i), typedCount: 0, highlighted: selected, outline: selected)
        }
        if !q.isEmpty && searchMatches.isEmpty { s.statusText = "No matches" }
        overlay.show(s)
    }

    // MARK: Scrolling

    /// The scroll area after (or before) `current` among `count`, wrapping around; nil when there are
    /// none yet. Never divides by zero and stays in range even if `current` is stale.
    static func cycledIndex(_ current: Int, count: Int, forward: Bool) -> Int? {
        guard count > 0 else { return nil }
        let next = current + (forward ? 1 : -1)
        return ((next % count) + count) % count
    }

    private func selectScrollArea(_ index: Int, moveMouse: Bool) {
        guard scrollAreas.indices.contains(index) else { return }
        activeScroll = index
        if moveMouse {
            let center = scrollAreas[index].center
            DispatchQueue.main.async { MouseSimulator.move(to: center) }
        }
        var s = baseState()
        s.scrollAreas = scrollAreas.map(\.frame)
        s.activeScrollIndex = index
        s.showScrollNumbers = settings.showScrollNumbers
        overlay.show(s)
    }

    private func handleScrollKey(_ key: KeyEvent) {
        let keys = settings.scrollKeyChars
        let ch = key.plainUppercased.first
        dashHeld = key.flags.contains(.shift)
        if pendingG && ch != "G" { pendingG = false }

        switch Int(key.keyCode) {
        case kVK_Escape:
            Log.write("deactivate: escape"); deactivate(); return
        case kVK_Tab:
            if let i = Self.cycledIndex(activeScroll, count: scrollAreas.count, forward: !key.flags.contains(.shift)) {
                selectScrollArea(i, moveMouse: true)
            }
            return
        case kVK_LeftArrow, kVK_UpArrow, kVK_RightArrow, kVK_DownArrow:
            if settings.arrowKeysScroll {
                let dir: CGVector
                switch Int(key.keyCode) {
                case kVK_LeftArrow: dir = CGVector(dx: 1, dy: 0)
                case kVK_RightArrow: dir = CGVector(dx: -1, dy: 0)
                case kVK_UpArrow: dir = CGVector(dx: 0, dy: 1)
                default: dir = CGVector(dx: 0, dy: -1)
                }
                hold(key.keyCode, dir)
            } else {
                let forward = key.keyCode == UInt16(kVK_RightArrow) || key.keyCode == UInt16(kVK_DownArrow)
                // scrollAreas is empty until the scan returns (and while "no scroll areas" shows): no `% 0`.
                if let i = Self.cycledIndex(activeScroll, count: scrollAreas.count, forward: forward) {
                    selectScrollArea(i, moveMouse: true)
                }
            }
            return
        default:
            break
        }

        guard let ch else { return }
        if let digit = ch.wholeNumberValue, key.plainCharacters.count == 1, digit >= 1 {
            selectScrollArea(digit - 1, moveMouse: true); return
        }
        if let idx = keys.firstIndex(of: ch) {
            let dirs = [CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0)]
            hold(key.keyCode, dirs[idx])
            return
        }
        guard settings.scrollCommands, scrollAreas.indices.contains(activeScroll) else { return }
        let half = scrollAreas[activeScroll].frame.height / 2
        switch ch {
        case "D": animate(dy: -half)
        case "U": animate(dy: half)
        case "G":
            if dashHeld {
                jump(dy: -1_000_000); pendingG = false
            } else if pendingG {
                jump(dy: 1_000_000); pendingG = false
            } else {
                pendingG = true
            }
        case " ":
            animate(dy: dashHeld ? half * 2 : -half * 2)
        default:
            break
        }
    }

    // MARK: Smooth scroll engine

    private var scrollPixelsPerSecond: CGFloat { CGFloat(current.scrollSpeed) * 260 }
    private var dashPixelsPerSecond: CGFloat { CGFloat(current.dashSpeed) * 520 }

    private func hold(_ keyCode: UInt16, _ dir: CGVector) {
        guard current.smoothScrolling else {
            // Discrete: one step per key press (and per key repeat), like a mouse wheel notch.
            let step = CGFloat(dashHeld ? current.dashSpeed * 30 : current.scrollSpeed * 15)
            DispatchQueue.main.async { [weak self] in
                self?.moveMouseIntoActiveArea()
                MouseSimulator.scroll(dx: Int32(dir.dx * step), dy: Int32(dir.dy * step))
                self?.scheduleScrollRescan()
            }
            return
        }
        heldScrollKeys[keyCode] = dir
        updateTargetVelocity()
    }

    private func updateTargetVelocity() {
        var v = CGVector.zero
        for d in heldScrollKeys.values { v.dx += d.dx; v.dy += d.dy }
        let speed = dashHeld ? dashPixelsPerSecond : scrollPixelsPerSecond
        targetVelocity = CGVector(dx: v.dx.clamped * speed, dy: v.dy.clamped * speed)
        if targetVelocity != .zero { ensureScrollTimer() }
    }

    private func animate(dy: CGFloat) {
        guard current.smoothScrolling else { jump(dy: dy); return }
        animRemaining.dy += dy
        ensureScrollTimer()
    }

    /// Instant jump (top / bottom): one large event, no animation.
    private func jump(dy: CGFloat) {
        // Never post events synchronously from inside the event-tap callback.
        DispatchQueue.main.async { [weak self] in
            self?.moveMouseIntoActiveArea()
            MouseSimulator.scroll(dx: 0, dy: Int32(dy))
        }
    }

    private func ensureScrollTimer() {
        guard scrollTimer == nil else { return }
        // Scrolling again: a rescan not yet started would only see moving content; the idle tick reschedules it.
        rescanWork?.cancel(); rescanWork = nil
        DispatchQueue.main.async { [weak self] in self?.moveMouseIntoActiveArea() }
        lastTick = CACurrentMediaTime()
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        scrollTimer = t
    }

    private func stopScrolling() {
        scrollTimer?.cancel()
        scrollTimer = nil
        heldScrollKeys = [:]
        velocity = .zero
        targetVelocity = .zero
        animRemaining = .zero
        fracX = 0; fracY = 0
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTick, 0.001), 0.05)
        lastTick = now

        // Ease current velocity toward the target (fast ramp-up, smooth stop).
        let accel: CGFloat = targetVelocity == .zero ? 10 : 14
        let k = min(1, CGFloat(dt) * accel)
        velocity.dx += (targetVelocity.dx - velocity.dx) * k
        velocity.dy += (targetVelocity.dy - velocity.dy) * k

        // Ease-out animation for page commands.
        var stepX = velocity.dx * CGFloat(dt)
        var stepY = velocity.dy * CGFloat(dt)
        if animRemaining != .zero {
            let f = min(1, CGFloat(dt) * 12)
            var ax = animRemaining.dx * f, ay = animRemaining.dy * f
            if abs(animRemaining.dx) < 2 { ax = animRemaining.dx }
            if abs(animRemaining.dy) < 2 { ay = animRemaining.dy }
            animRemaining.dx -= ax; animRemaining.dy -= ay
            stepX += ax; stepY += ay
        }

        fracX += stepX; fracY += stepY
        let ix = Int32(fracX.rounded(.towardZero)), iy = Int32(fracY.rounded(.towardZero))
        fracX -= CGFloat(ix); fracY -= CGFloat(iy)
        if ix != 0 || iy != 0 { MouseSimulator.scroll(dx: ix, dy: iy) }

        let idle = targetVelocity == .zero && abs(velocity.dx) < 4 && abs(velocity.dy) < 4 && animRemaining == .zero
        if idle {
            scrollTimer?.cancel(); scrollTimer = nil
            velocity = .zero; fracX = 0; fracY = 0
            scheduleScrollRescan()
        }
    }

    /// Content moved under the overlay: re-scan the scroll areas shortly after scrolling stops
    /// and redraw the numbers, keeping the current area selected.
    private func scheduleScrollRescan() {
        rescanWork?.cancel()
        let gen = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode == .scrolling, gen == self.generation, let app = self.currentApp else { return }
            var opts = ElementScanner.Options()
            opts.timeBudget = 1.0
            opts.cancellation = self.scanCancel
            self.scanQueue.async {
                let areas = ElementScanner(options: opts).scanScrollAreas(app: app)
                DispatchQueue.main.async {
                    guard self.mode == .scrolling, gen == self.generation else { return }
                    guard self.validateScanFocus() else { return }
                    // An empty current result invalidates the old overlay too; never leave stale areas
                    // drawn just because the previous scan succeeded.
                    if areas.isEmpty {
                        Log.write("deactivate: scroll re-scan found no visible areas")
                        self.deactivate()
                        return
                    }
                    // Anchor on the selection as it is now, not when the scan started: a Tab / digit
                    // pressed while the scan ran must stick.
                    let anchor = self.scrollAreas.indices.contains(self.activeScroll) ? self.scrollAreas[self.activeScroll].frame : nil
                    self.scrollAreas = areas
                    let idx = anchor.flatMap { Self.closestIndex(to: $0, in: areas.map(\.frame)) } ?? 0
                    self.selectScrollArea(idx, moveMouse: false)
                }
            }
        }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// The one of `frames` that best matches `frame` (sum of edge distances), so a rescan keeps the
    /// same pane selected, even among nested areas that share a centre. nil when `frames` is empty.
    static func closestIndex(to frame: CGRect, in frames: [CGRect]) -> Int? {
        func distance(_ r: CGRect) -> CGFloat {
            abs(r.minX - frame.minX) + abs(r.minY - frame.minY) + abs(r.maxX - frame.maxX) + abs(r.maxY - frame.maxY)
        }
        return frames.indices.min { distance(frames[$0]) < distance(frames[$1]) }
    }

    private func moveMouseIntoActiveArea() {
        guard scrollAreas.indices.contains(activeScroll) else { return }
        let mouse = Geometry.quartzPoint(fromCocoa: NSEvent.mouseLocation)
        if !scrollAreas[activeScroll].frame.contains(mouse) { MouseSimulator.move(to: scrollAreas[activeScroll].center) }
    }
}

private extension CGFloat {
    var clamped: CGFloat { Swift.max(-1, Swift.min(1, self)) }
}

/// Synthetic key events used to reuse arrow-key handling for ⌃N / ⌃P.
private enum KeyEventStub {
    static let down = KeyEvent(keyCode: UInt16(kVK_DownArrow))
    static let up = KeyEvent(keyCode: UInt16(kVK_UpArrow))
}

extension KeyEvent {
    convenience init(keyCode: UInt16) {
        self.init(keyCode: keyCode, flags: [], isRepeat: false, type: .keyDown, plainCharacters: "", characters: "")
    }
}
