import AppKit
import Carbon.HIToolbox
import ServiceManagement

/// Pure logic checks for Keyrow's clicking, search and scrolling modes. Runs before NSApplication
/// starts and never creates an event tap, sends input or changes user settings.
enum SelfTest {
    private static var passed = 0
    private static var failures: [String] = []
    private static var group = ""

    static func run() -> Bool {
        print("Keyrow self-test")
        section("ModeCommand", modeCommand)
        section("LabelGenerator", labelGenerator)
        section("Shortcut", shortcut)
        section("KeyEvent lazy content", keyEventContent)
        section("ModeController.cycledIndex", scrollCycle)
        section("ModeController scroll area choice", scrollChoice)
        section("FrontApplication focus resolution", frontApplication)
        section("Search ranking and numbered picks", searchRanking)
        section("ElementScanner window matching", windowMatching)
        section("ElementScanner scroll window order", scrollWindowOrder)
        section("ElementScanner occlusion", occlusion)
        section("ElementScanner cancelled scans", scanStops)
        section("LabelLayout metrics cache", labelMetrics)
        section("LabelLayout display ownership", labelOwner)
        section("ModeController key pass-through", modePassThrough)
        section("SwallowedPress", swallowedPress)
        section("ModifierOnlyTracker", modifierOnly)
        section("Localization", localization)
        section("NSColor(hex:)", colorHex)
        section("SettingsMigration", settingsMigration)
        section("AboutView.markdown", aboutMarkdown)
        section("LoginItem", loginItem)
        print("")
        if failures.isEmpty {
            print("PASS  \(passed) checks")
        } else {
            print("FAIL  \(failures.count) of \(passed + failures.count) checks failed:")
            for f in failures { print("  - \(f)") }
        }
        return failures.isEmpty
    }

    private static func section(_ name: String, _ body: () -> Void) {
        group = name
        print("\n[\(name)]")
        body()
    }

    @discardableResult
    private static func check(_ ok: Bool, _ what: String, line: Int = #line) -> Bool {
        if ok {
            passed += 1
            print("  ok    \(what)")
        } else {
            failures.append("\(group): \(what) (SelfTest.swift:\(line))")
            print("  FAIL  \(what)  (SelfTest.swift:\(line))")
        }
        return ok
    }

    private static func equal<T: Equatable>(_ got: T, _ want: T, _ what: String, line: Int = #line) {
        check(got == want, got == want ? "\(what) = \(want)" : "\(what): expected \(want), got \(got)", line: line)
    }

    private static func info(_ text: String) { print("  info  \(text)") }

    private static func modeCommand() {
        equal(ModeCommand(argument: "--clicking"), .clicking, "skhd clicking command")
        equal(ModeCommand(argument: "--search"), .search, "skhd search command")
        equal(ModeCommand(argument: "--scrolling"), .scrolling, "skhd scrolling command")
        equal(ModeCommand(argument: "--unknown"), nil, "unknown commands are rejected")
    }

    private static func labelGenerator() {
        func problem(_ labels: [String], count: Int, alphabet: [Character]) -> String? {
            if labels.count != count { return "got \(labels.count) labels" }
            if labels.contains(where: \.isEmpty) { return "empty label" }
            if Set(labels).count != labels.count { return "duplicate labels" }
            let allowed = Set(alphabet)
            if let bad = labels.first(where: { !$0.allSatisfy(allowed.contains) }) { return "foreign character in \(bad)" }
            let sorted = labels.sorted()
            if let (a, b) = zip(sorted, sorted.dropFirst()).first(where: { $1.hasPrefix($0) }) { return "\(a) is a prefix of \(b)" }
            if zip(labels, labels.dropFirst()).contains(where: { $0.count > $1.count }) { return "not shortest-first" }
            return nil
        }
        for alphabet in [Array(Settings.defaultLabelCharacters), Array("AB"), Array("ASDF")] {
            var firstProblem: String?
            for n in 0...600 {
                if let p = problem(LabelGenerator.labels(count: n, alphabet: alphabet), count: n, alphabet: alphabet) {
                    firstProblem = "count \(n): \(p)"
                    break
                }
            }
            check(firstProblem == nil, "alphabet \(String(alphabet)), counts 0–600: exact, unique, prefix-free, shortest first"
                  + (firstProblem.map { " — \($0)" } ?? ""))
        }
        let alpha = Array(Settings.defaultLabelCharacters)
        equal(LabelGenerator.labels(count: 1, alphabet: alpha).map(\.count), [1], "one target gets a one-letter label")
        check(LabelGenerator.labels(count: alpha.count, alphabet: alpha).allSatisfy { $0.count == 1 }, "single-letter labels fill the alphabet")
        equal(LabelGenerator.labels(count: 100, alphabet: alpha).map(\.count).max(), 2, "100 targets need at most two letters")
        equal(LabelGenerator.labels(count: 5, alphabet: ["A"]), [], "a one-letter alphabet yields no labels")
        equal(LabelGenerator.labels(count: 0, alphabet: alpha), [], "zero targets yield no labels")
    }

    private static func shortcut() {
        let hyper: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
        let hyperJ = Shortcut(keyCode: 38, flags: hyper)
        check(hyperJ.matches(keyCode: 38, flags: hyper.union([.capsLock, .function, .numericPad])), "Hyper-J ignores caps lock / fn / keypad flags")
        check(!hyperJ.matches(keyCode: 38, flags: [.control, .option, .command]), "Hyper-J needs all four modifiers")
        check(!hyperJ.matches(keyCode: 40, flags: hyper), "Hyper-J does not match Hyper-K")
        check(!hyperJ.matchesModifierOnly(flags: hyper, modifierKeyCode: 54), "a key shortcut never matches as modifier-only")

        let rcmd = Shortcut(keyCode: nil, flags: .command, modifierKeyCode: 54)
        check(rcmd.isModifierOnly && !rcmd.isEmpty, "right ⌘ shortcut is modifier-only")
        check(rcmd.matchesModifierOnly(flags: .command, modifierKeyCode: 54), "right ⌘ fires on right ⌘")
        check(!rcmd.matchesModifierOnly(flags: .command, modifierKeyCode: 55), "right ⌘ ignores left ⌘")
        check(!rcmd.matchesModifierOnly(flags: [.command, .shift], modifierKeyCode: 54), "right ⌘ ignores ⌘⇧")
        let eitherCmd = Shortcut(keyCode: nil, flags: .command)
        check(eitherCmd.matchesModifierOnly(flags: .command, modifierKeyCode: 54) && eitherCmd.matchesModifierOnly(flags: .command, modifierKeyCode: 55), "side-agnostic ⌘ fires on either side")
        equal(Shortcut(keyCode: 38, flags: .command, modifierKeyCode: 54).modifierKeyCode, nil, "key shortcuts drop modifierKeyCode")
        check(Shortcut(keyCode: nil, flags: []).isEmpty, "no key and no modifiers is empty")
        equal(rcmd.displayString, "Right ⌘", "modifier-only displayString")
        equal(Shortcut(keyCode: 49, flags: [.command, .shift]).displayString, "⇧⌘Space", "key displayString")

        let enc = JSONEncoder(), dec = JSONDecoder()
        let back = (try? enc.encode(rcmd)).flatMap { try? dec.decode(Shortcut.self, from: $0) }
        equal(back, rcmd, "modifier-only shortcut round-trips through JSON")
        let old = try? dec.decode(Shortcut.self, from: Data(#"{"keyCode":38,"modifiers":1048576}"#.utf8))
        check(old?.matches(keyCode: 38, flags: .command) == true && old?.modifierKeyCode == nil, "old shortcut JSON still decodes")
    }

    private static func keyEventContent() {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 38, keyDown: true) else {
            check(false, "create a Unicode key-event fixture")
            return
        }
        var chars = Array("j".utf16)
        event.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: &chars)
        let key = KeyEvent(event: event, type: .keyDown)
        equal(key.keyCode, 38, "lazy event keeps its key code")
        equal(key.characters, "j", "typed characters are extracted on first access")
        equal(key.plainCharacters, "j", "plain characters use the modifier-free copy")
        equal(key.plainUppercased, "J", "plain uppercase is cached with the same content")
        equal(key.characters, "j", "repeated character reads are stable")
        equal(key.isRepeat, false, "lazy event keeps repeat metadata")
    }

    private static func scrollCycle() {
        equal(ModeController.cycledIndex(0, count: 0, forward: true), nil, "forward with no scroll areas")
        equal(ModeController.cycledIndex(0, count: 0, forward: false), nil, "backward with no scroll areas")
        equal(ModeController.cycledIndex(0, count: 3, forward: true), 1, "next of three")
        equal(ModeController.cycledIndex(2, count: 3, forward: true), 0, "last wraps to first")
        equal(ModeController.cycledIndex(0, count: 3, forward: false), 2, "first wraps to last")
        equal(ModeController.cycledIndex(0, count: 1, forward: false), 0, "single area stays selected")
        equal(ModeController.cycledIndex(7, count: 3, forward: false), 0, "stale index lands in range")
    }

    private static func scrollChoice() {
        let web = CGRect(x: 36, y: 0, width: 2092, height: 1197)
        let main = CGRect(x: 48, y: 54, width: 1369, height: 1131)
        let side = CGRect(x: 1433, y: 54, width: 684, height: 1132)
        let frames = [web, main, side]
        equal(ModeController.innermostIndex(containing: CGPoint(x: 1700, y: 500), in: frames), 2, "mouse over right pane picks it")
        equal(ModeController.innermostIndex(containing: CGPoint(x: 500, y: 500), in: frames), 1, "mouse over conversation picks it")
        equal(ModeController.innermostIndex(containing: CGPoint(x: 40, y: 10), in: frames), 0, "mouse only inside web area picks it")
        equal(ModeController.innermostIndex(containing: CGPoint(x: 3000, y: 10), in: frames), nil, "mouse outside every area")
        equal(ModeController.innermostIndex(containing: .zero, in: []), nil, "no areas")

        let outer = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let inner = CGRect(x: 10, y: 10, width: 980, height: 780)
        equal(ModeController.closestIndex(to: inner, in: [outer, inner]), 1, "concentric nested inner stays selected")
        equal(ModeController.closestIndex(to: outer, in: [outer, inner]), 0, "concentric nested outer stays selected")
        equal(ModeController.closestIndex(to: side, in: [web, main, side.offsetBy(dx: 0, dy: -30)]), 2, "moved pane is still matched")
        equal(ModeController.closestIndex(to: side, in: []), nil, "no areas after rescan")
    }

    private static func searchRanking() {
        equal(ModeController.searchRank(title: "Settings", query: "settings"), 0, "exact match ranks first")
        equal(ModeController.searchRank(title: "Settings", query: "set"), 1, "prefix match")
        equal(ModeController.searchRank(title: "Account Settings", query: "set"), 2, "start of a later word")
        equal(ModeController.searchRank(title: "Reset", query: "set"), 3, "inside a word")
        equal(ModeController.searchRank(title: "Inbox", query: "set"), nil, "no match")
        equal(ModeController.searchRank(title: "Reset all settings", query: "set"), 2, "a later word start beats an earlier inner match")
        equal(ModeController.numberedPick(digit: 2, query: "set", matchCount: 5), 1, "digit picks its numbered match")
        equal(ModeController.numberedPick(digit: 6, query: "set", matchCount: 5), nil, "no match with that number")
        equal(ModeController.numberedPick(digit: 2, query: "", matchCount: 5), nil, "before any letter a digit is searched for")
        equal(ModeController.numberedPick(digit: 0, query: "abc", matchCount: 5), nil, "0 is never a pick")
        equal(ModeController.numberedPick(digit: 3, query: "20", matchCount: 5), nil, "a digits-only query keeps taking digits")
    }

    private static func frontApplication() {
        equal(FrontApplication.preferredPID(focused: 200, workspace: 100), 200,
              "AX focus wins when yabai and NSWorkspace briefly disagree")
        equal(FrontApplication.preferredPID(focused: nil, workspace: 100), 100,
              "NSWorkspace is the fallback when AX focus is unavailable")
        equal(FrontApplication.preferredPID(focused: 0, workspace: 100), 100,
              "an invalid AX PID does not hide the workspace fallback")
        equal(FrontApplication.preferredPID(focused: nil, workspace: nil), nil,
              "no focus source resolves to no app")
        equal(FrontApplication.windowOwnerPID(focused: 200, onScreen: [100, 200]), 200,
              "a focused app with a visible window is scrolled even when another window is in front")
        equal(FrontApplication.windowOwnerPID(focused: 200, onScreen: [100, 300]), 100,
              "a focused app that hid its last window yields to the top visible window")
        equal(FrontApplication.windowOwnerPID(focused: 200, onScreen: []), 200,
              "an empty screen keeps the focused app")
    }

    private static func windowMatching() {
        let stack = CGRect(x: 36, y: 30, width: 1400, height: 1100)
        let other = CGRect(x: 1500, y: 30, width: 500, height: 700)
        let screen = [
            ElementScanner.ScreenWindow(id: 11, pid: 100, frame: stack, alpha: 1),
            ElementScanner.ScreenWindow(id: 12, pid: 100, frame: stack, alpha: 1),
            ElementScanner.ScreenWindow(id: 13, pid: 100, frame: other, alpha: 1),
            ElementScanner.ScreenWindow(id: 50, pid: 200, frame: other, alpha: 1),
        ]
        func match(_ id: CGWindowID?, _ frame: CGRect, pid: pid_t = 100, claimed: Set<Int> = [],
                   allIDs: Set<CGWindowID> = [], focused: Bool = false) -> Int? {
            ElementScanner.matchedWindowIndex(id: id, frame: frame, pid: pid, in: screen, claimed: claimed,
                                              allIDs: { allIDs }, isFocused: focused)
        }
        equal(match(12, stack), 1, "CGWindowID selects the exact yabai stack member")
        equal(match(999, stack, allIDs: [999], focused: true), nil,
              "a known off-Space AX ID never falls back to an identical frame")
        equal(match(999, other, focused: true), 2,
              "an unknown Electron ID uses the unique frame of the globally focused window")
        equal(match(999, other), nil, "an unknown ID cannot frame-match a background window")
        equal(match(nil, stack, focused: true), nil, "a frame-only match rejects ambiguous yabai stack members")
        equal(match(nil, other, focused: true), 2, "a frame-only match accepts one focused unclaimed window")
        equal(match(nil, other), nil, "a window without an ID cannot frame-match in the background")
        equal(match(nil, other, claimed: [2], focused: true), nil, "a frame-only match cannot claim a window twice")
        equal(match(nil, other, pid: 999, focused: true), nil, "an app absent from the current Space gets no window root")
        equal(match(11, stack, claimed: [0]), nil, "an AX duplicate cannot claim the same CG window twice")

        var exactLoads = 0
        _ = ElementScanner.matchedWindowIndex(id: 12, frame: stack, pid: 100, in: screen, claimed: [],
                                              allIDs: { exactLoads += 1; return [] }, isFocused: false)
        equal(exactLoads, 0, "an exact CGWindowID match never loads the all-Space list")
        var backgroundLoads = 0
        _ = ElementScanner.matchedWindowIndex(id: 999, frame: other, pid: 100, in: screen, claimed: [],
                                              allIDs: { backgroundLoads += 1; return [] }, isFocused: false)
        equal(backgroundLoads, 0, "a background ID mismatch never loads the all-Space list")
        var electronLoads = 0
        _ = ElementScanner.matchedWindowIndex(id: 999, frame: other, pid: 100, in: screen, claimed: [],
                                              allIDs: { electronLoads += 1; return [] }, isFocused: true)
        equal(electronLoads, 1, "the Electron fallback loads the all-Space list once on demand")
    }

    private static func scrollWindowOrder() {
        let el = AXElement.application(pid: getpid())
        let back = ScrollArea(element: el, frame: CGRect(x: 0, y: 0, width: 2000, height: 1100), windowRank: 1)
        let frontSmall = ScrollArea(element: el, frame: CGRect(x: 0, y: 0, width: 300, height: 400), windowRank: 0)
        let frontBig = ScrollArea(element: el, frame: CGRect(x: 0, y: 0, width: 900, height: 800), windowRank: 0)
        let sorted = ElementScanner.sortedForScrolling([back, frontSmall, frontBig])
        equal(sorted.map(\.windowRank), [0, 0, 1], "front window areas come before a bigger back window")
        equal(sorted.first?.frame.width, 900, "default is the front window's largest area")
    }

    private static func occlusion() {
        let stack = CGRect(x: 36, y: 30, width: 1400, height: 1100)
        let screen = [
            ElementScanner.ScreenWindow(id: 11, pid: 100, frame: stack, alpha: 1),
            ElementScanner.ScreenWindow(id: 50, pid: 200, frame: stack.insetBy(dx: -4, dy: -4), alpha: 1),
            ElementScanner.ScreenWindow(id: 12, pid: 100, frame: stack, alpha: 1),
            ElementScanner.ScreenWindow(id: 13, pid: 100, frame: CGRect(x: 1000, y: 30, width: 900, height: 600), alpha: 1),
            ElementScanner.ScreenWindow(id: 14, pid: 100, frame: CGRect(x: 2000, y: 30, width: 500, height: 500), alpha: 1),
        ]
        let hides: (Int) -> Bool = { screen[$0].pid == 100 }
        func covers(_ i: Int) -> [CGRect] { ElementScanner.occluders(of: i, clip: screen[i].frame, in: screen, hides: hides) }
        equal(covers(0), [], "front window has no occluders")
        equal(covers(2), [stack], "stack member is covered by its top window")
        equal(ElementScanner.visibleParts(of: stack, minus: covers(2)), [], "entirely hidden stack member is skipped")
        check(!ElementScanner.rootIsVisible(clip: stack, occluders: covers(2)),
              "a fully covered root cannot be resurrected with empty occluders")
        check(ElementScanner.rootIsVisible(clip: stack, occluders: []), "an uncovered root remains visible")
        let win = CGRect(x: 0, y: 0, width: 2128, height: 1197)
        equal(ElementScanner.windowFallbackFrame(clip: win, occluders: []), win, "a window without exposed areas scrolls as a whole")
        equal(ElementScanner.windowFallbackFrame(clip: win, occluders: [CGRect(x: 0, y: 0, width: 1800, height: 1197)]),
              CGRect(x: 1800, y: 0, width: 328, height: 1197), "the fallback area is the window's visible part")
        equal(ElementScanner.windowFallbackFrame(clip: win, occluders: [win]), nil, "a covered window gives no fallback area")
        equal(ElementScanner.windowFallbackFrame(clip: CGRect(x: 0, y: 0, width: 300, height: 100), occluders: []), nil,
              "a small panel gives no fallback area")
        equal(ElementScanner.visibleParts(of: stack, minus: [stack.insetBy(dx: 1, dy: 1)]), [], "one-point slivers do not count as visible")
        equal(covers(4), [], "window with nothing overlapping has no occluders")

        let back = screen[3].frame
        equal(ElementScanner.visibleParts(of: back, minus: covers(3)), [CGRect(x: 1436, y: 30, width: 464, height: 600)], "only the exposed part of an overlapped window remains")
        let hiddenLink = CGRect(x: 1100, y: 200, width: 120, height: 20)
        equal(ElementScanner.largestVisiblePart(of: hiddenLink, minus: covers(3)), nil, "covered link gets no label")
        let straddling = CGRect(x: 1400, y: 300, width: 100, height: 22)
        let shown = ElementScanner.largestVisiblePart(of: straddling, minus: covers(3))
        equal(shown, CGRect(x: 1436, y: 300, width: 64, height: 22), "partially covered link uses its visible part")
        check(shown.map { !stack.contains(CGPoint(x: $0.midX, y: $0.midY)) } == true, "its click point is outside the front window")
        let tiny = CGRect(x: 5, y: 5, width: 4, height: 4)
        equal(ElementScanner.visibleParts(of: tiny, minus: [CGRect(x: 100, y: 100, width: 50, height: 50)]), [tiny], "non-overlapping rect is unchanged")
        let middle = ElementScanner.largestVisiblePart(of: CGRect(x: 0, y: 0, width: 1000, height: 800), minus: [CGRect(x: 300, y: 100, width: 400, height: 200)])
        equal(middle, CGRect(x: 0, y: 300, width: 1000, height: 500), "floating window leaves the biggest uncovered band")
        equal(ElementScanner.visibleParts(of: CGRect(x: 0, y: 0, width: 100, height: 100), minus: [CGRect(x: 100, y: 0, width: 50, height: 100)]), [CGRect(x: 0, y: 0, width: 100, height: 100)], "touching windows do not cover each other")
    }

    private static func scanStops() {
        check(ElementScanner.timedOut(.cannotComplete, elapsed: 1.0, timeout: 1.0), "cannot-complete after timeout means hung")
        check(!ElementScanner.timedOut(.cannotComplete, elapsed: 0.05, timeout: 1.0), "immediate cannot-complete is an answer")
        check(!ElementScanner.timedOut(.attributeUnsupported, elapsed: 1.0, timeout: 1.0), "other slow errors are not timeouts")
        check(!ElementScanner.timedOut(.success, elapsed: 1.0, timeout: 1.0), "slow success is not a timeout")
        let cancel = ScanCancellation()
        check(!cancel.isCancelled, "new scan is not cancelled")
        cancel.cancel()
        check(cancel.isCancelled, "cancellation sticks")

        var cancelled = ElementScanner.Options()
        cancelled.cancellation = cancel
        var expired = ElementScanner.Options()
        expired.timeBudget = -1
        for (name, opts) in [("cancelled", cancelled), ("out-of-time", expired)] {
            let started = Date()
            let found = ElementScanner(options: opts).scanClickables(app: .current).count + ElementScanner(options: opts).scanScrollAreas(app: .current).count
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            check(found == 0 && ms < 300, "\(name) scan returns at once (\(ms) ms)")
        }
    }

    private static func labelMetrics() {
        LabelLayout.resetMetricsForTesting()
        defer { LabelLayout.resetMetricsForTesting() }
        let frame = CGRect(x: 100, y: 200, width: 240, height: 24)
        let font = LabelLayout.font(12)
        for position in [LabelPosition.left, .center, .above] {
            let cached = LabelLayout.box(for: frame, label: "AS", font: font, position: position)
            let original = LabelLayout.box(for: frame, label: "AS", fontSize: 12, position: position)
            equal(cached, original, "cached text metrics preserve \(position) geometry")
        }
        equal(LabelLayout.metricsMeasurementsForTesting, 1, "three layouts and both box entry points share one exact measurement")
        let larger = LabelLayout.box(for: frame, label: "AS", fontSize: 13, position: .left)
        equal(LabelLayout.metricsMeasurementsForTesting, 2, "font size is part of the metrics cache key")
        check(larger.height > LabelLayout.box(for: frame, label: "AS", font: font, position: .left).height,
              "cached geometry still changes with font size")
    }

    private static func labelOwner() {
        let screens = [CGRect(x: 0, y: 0, width: 2128, height: 1197), CGRect(x: -540, y: 412, width: 540, height: 960)]
        func owner(_ frame: CGRect, _ position: LabelPosition, labelWidth w: CGFloat = 22) -> Int? {
            let h: CGFloat = 18
            let box: CGRect
            switch position {
            case .left: box = CGRect(x: frame.minX - 2, y: frame.midY - h / 2, width: w, height: h)
            case .center: box = CGRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h)
            case .above: box = CGRect(x: frame.midX - w / 2, y: frame.minY - h - 2, width: w, height: h)
            }
            return LabelLayout.owningScreen(of: LabelLayout.clickPoint(for: frame, box: box, position: position), among: screens)
        }
        let row = CGRect(x: 38, y: 600, width: 260, height: 22)
        equal(owner(row, .center), 0, "centre label belongs to display 1")
        equal(owner(CGRect(x: 0, y: 700, width: 900, height: 400), .left), 0, "left label belongs to display 1")
        equal(owner(CGRect(x: -300, y: 600, width: 300, height: 22), .center), 1, "element at display 2 edge belongs to display 2")
        equal(owner(CGRect(x: -30, y: 600, width: 28, height: 22), .left), 1, "small element keeps its own display")
        equal(owner(CGRect(x: 10, y: 380, width: 200, height: 40), .above), 0, "above label uses element display")
        equal(LabelLayout.owningScreen(of: CGPoint(x: 0, y: 500), among: screens), 0, "shared edge has one owner")
        equal(LabelLayout.owningScreen(of: CGPoint(x: -0.5, y: 500), among: screens), 1, "just left of shared edge uses display 2")
        equal(LabelLayout.owningScreen(of: CGPoint(x: -100, y: 100), among: screens), 0, "off-screen point uses nearest display")
        equal(LabelLayout.owningScreen(of: CGPoint(x: -200, y: 1500), among: screens), 1, "point below display 2 uses display 2")
        equal(LabelLayout.owningScreen(of: CGPoint(x: 10, y: 10), among: []), nil, "no displays means no owner")
    }

    private static func modePassThrough() {
        func key(_ code: Int, _ flags: NSEvent.ModifierFlags, _ plain: String = "") -> KeyEvent {
            KeyEvent(keyCode: UInt16(code), flags: flags, isRepeat: false, type: .keyDown, plainCharacters: plain, characters: plain)
        }
        let alphabet = Array("ASDFJKL")
        func passes(_ k: KeyEvent, _ mode: ModeController.Mode, typed: String = "", query: String = "") -> Bool {
            ModeController.passesThrough(k, mode: mode, labelAlphabet: alphabet, typed: typed, query: query)
        }
        equal(passes(key(kVK_Return, .command, "\r"), .search, query: "send"), false, "search ⌘Return double-clicks")
        equal(passes(key(kVK_ANSI_KeypadEnter, .option), .search, query: "send"), false, "search ⌥Enter middle-clicks")
        equal(passes(key(kVK_Return, .control, "\r"), .search, query: "send"), false, "search ⌃Return hovers")
        equal(passes(key(kVK_Return, .command, "\r"), .search, query: "  "), true, "search ⌘Return without query passes")
        equal(passes(key(kVK_ANSI_A, .command, "a"), .search, query: "send"), true, "search ⌘A passes")
        equal(passes(key(kVK_ANSI_N, .control, "n"), .search, query: "send"), false, "search ⌃N moves selection")
        equal(passes(key(kVK_Return, .command, "\r"), .clicking, typed: "A"), false, "clicking ⌘Return after label double-clicks")
        equal(passes(key(kVK_Return, .command, "\r"), .clicking), true, "clicking ⌘Return without label passes")
        equal(passes(key(kVK_ANSI_A, .command, "a"), .clicking), false, "clicking ⌘ plus label is consumed")
        equal(passes(key(kVK_Delete, .command), .clicking, typed: "A"), true, "clicking ⌘Delete passes")
        equal(passes(key(kVK_Return, .command, "\r"), .scrolling), true, "scrolling ⌘Return passes")
        equal(passes(key(kVK_Return, [], "\r"), .search), false, "plain Return never passes")
        equal(passes(key(kVK_Escape, .command), .clicking), false, "⌘Escape still leaves the mode")
    }

    private static func swallowedPress() {
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = .option, type: CGEventType = .keyDown, repeat r: Bool = false) -> KeyEvent {
            KeyEvent(keyCode: code, flags: flags, isRepeat: r, type: type, plainCharacters: "", characters: "")
        }
        func run(_ events: [KeyEvent], holding held: UInt16? = 38) -> [Bool] {
            var p = SwallowedPress()
            if let held { p.hold(key(held)) }
            return events.map { p.swallows($0) }
        }
        let j = UInt16(38), k = UInt16(40)
        equal(run([key(j, repeat: true), key(j, repeat: true), key(j, type: .keyUp)]), [true, true, true], "consumed key repeats and release are swallowed")
        equal(run([key(j, [], repeat: true), key(j, [], type: .keyUp)]), [true, true], "modifier release does not expose key repeats")
        equal(run([key(j, type: .keyUp), key(j, repeat: true), key(j, type: .keyUp)]), [true, false, false], "release ends the press")
        equal(run([key(j), key(j, repeat: true), key(j, type: .keyUp)]), [false, false, false], "fresh keyDown ends stale press")
        equal(run([key(k), key(k, repeat: true), key(k, type: .keyUp), key(j, repeat: true), key(j, type: .keyUp)]), [false, false, false, true, true], "other keys pass while held key remains swallowed")
        equal(run([key(j, type: .flagsChanged)]), [false], "flagsChanged is never swallowed")
        equal(run([key(j, repeat: true), key(j, type: .keyUp)], holding: nil), [false, false], "nothing held means nothing swallowed")
    }

    private static func modifierOnly() {
        typealias F = NSEvent.ModifierFlags
        func run(_ shortcuts: [Shortcut], _ events: [(F?, UInt16)]) -> [String] {
            var t = ModifierOnlyTracker()
            var fired: [String] = []
            for (flags, code) in events {
                guard let flags else { t.cancel(); continue }
                if let s = t.handle(flags: flags, keyCode: code, shortcuts: shortcuts) { fired.append(s.displayString) }
            }
            return fired
        }
        let ctrlAlt = Shortcut(keyCode: nil, flags: [.control, .option])
        let cmdShift = Shortcut(keyCode: nil, flags: [.command, .shift])
        let alt = Shortcut(keyCode: nil, flags: .option)
        let altShift = Shortcut(keyCode: nil, flags: [.option, .shift])
        let anyCmd = Shortcut(keyCode: nil, flags: .command)
        let rcmd = Shortcut(keyCode: nil, flags: .command, modifierKeyCode: 54)
        let ctrlAltPress: [(F?, UInt16)] = [([.control], 59), ([.control, .option], 58)]

        equal(run([ctrlAlt], ctrlAltPress + [([.option], 59), ([], 58)]), ["⌃⌥"], "⌃⌥ with ⌃ released first fires")
        equal(run([ctrlAlt], ctrlAltPress + [([.control], 58), ([], 59)]), ["⌃⌥"], "⌃⌥ with ⌥ released first fires")
        equal(run([cmdShift], [([.shift], 56), ([.command, .shift], 55), ([.command], 56), ([], 55)]), ["⇧⌘"], "⇧⌘ released one by one fires")
        equal(run([ctrlAlt], [([.control], 59), ([], 59)]), [], "⌃ alone does not fire ⌃⌥")
        equal(run([ctrlAlt], ctrlAltPress + [(nil, 0), ([.option], 59), ([], 58)]), [], "key or click cancels modifier-only shortcut")
        equal(run([ctrlAlt], ctrlAltPress + [([.control, .option, .command], 55), ([.control, .option], 55), ([.option], 59), ([], 58)]), [], "extra modifier makes a chord")
        equal(run([alt], [([.option], 58), ([.option, .command], 55), ([.option], 55), ([], 58)]), [], "⌥⌘ released to ⌥ does not fire")
        equal(run([alt], [([.option], 58), (nil, 0), ([.option, .command], 55), ([.option], 55), ([], 58)]), [], "cancelled ⌥ does not re-arm")
        equal(run([anyCmd], [([.command], 55), ([.command, .shift], 56), ([.command], 56), ([], 55)]), [], "⌘⇧ released to ⌘ does not arm ⌘")
        equal(run([alt, altShift], [([.option], 58), ([.option, .shift], 56), ([.option], 56), ([], 58)]), ["⌥⇧"], "larger matching shortcut fires")
        equal(run([alt, altShift], [([.option], 58), ([], 58)]), ["⌥"], "smaller shortcut still fires alone")
        equal(run([rcmd], [([.command], 54), ([], 54)]), ["Right ⌘"], "right ⌘ tap fires")
        equal(run([rcmd], [([.command], 55), ([], 55)]), [], "left ⌘ does not fire right ⌘")
        equal(run([rcmd], [([.command], 55), ([.command], 54), ([.command], 54), ([], 55)]), [], "both command keys do not fire right-only shortcut")
        equal(run([ctrlAlt], [(nil, 0)] + ctrlAltPress + [([.option], 59), ([], 58)]), ["⌃⌥"], "key before press does not block it")
        equal(run([ctrlAlt], ctrlAltPress + [(nil, 0), ([.option], 59), ([], 58)] + ctrlAltPress + [([.option], 59), ([], 58)]), ["⌃⌥"], "cancelled press does not affect next press")
        equal(run([ctrlAlt], ctrlAltPress + [([.control], 59), ([], 59)]), [], "missed releases do not fire stale shortcut")
        check(!ModifierOnlyTracker.isUserScroll(phase: [], momentumPhase: .changed), "trackpad momentum does not cancel a modifier shortcut")
        check(ModifierOnlyTracker.isUserScroll(phase: .began, momentumPhase: []), "a real scroll cancels a modifier shortcut")
    }

    private static func zhKeys(in source: String) -> [String]? {
        guard let start = source.range(of: "static let zh: [String: String] = [") else { return nil }
        let chars = Array(source[start.upperBound...])
        var keys: [String] = []
        var i = 0, depth = 1
        while i < chars.count, depth > 0 {
            let c = chars[i]
            if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                while i < chars.count, chars[i] != "\n" { i += 1 }
                continue
            }
            if c == "[" { depth += 1 }
            if c == "]" { depth -= 1 }
            if c == "\"" {
                var lit = ""
                i += 1
                while i < chars.count, chars[i] != "\"" {
                    if chars[i] == "\\", i + 1 < chars.count { lit.append(chars[i]); i += 1 }
                    lit.append(chars[i])
                    i += 1
                }
                i += 1
                var k = i
                while k < chars.count, chars[k].isWhitespace { k += 1 }
                if k < chars.count, chars[k] == ":" { keys.append(lit) }
                continue
            }
            i += 1
        }
        return depth == 0 ? keys : nil
    }

    private static func localization() {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Core/Localization.swift")
        if let text = try? String(contentsOf: source, encoding: .utf8), let keys = zhKeys(in: text) {
            var seen = Set<String>(), dups: [String] = []
            for k in keys where !seen.insert(k).inserted { dups.append(k) }
            check(dups.isEmpty, "Localization.zh has no duplicate keys (\(keys.count) keys)" + (dups.isEmpty ? "" : "; duplicates: \(dups)"))
            guard dups.isEmpty else { return }
            equal(Localization.zh.count, keys.count, "Localization.zh entry count")
        } else {
            info("source not found; checking the table directly")
            check(!Localization.zh.isEmpty, "Localization.zh builds without trapping")
        }
        let empty = Localization.zh.filter { $0.value.isEmpty }.map(\.key)
        check(empty.isEmpty, "no empty translations" + (empty.isEmpty ? "" : ": \(empty)"))
    }

    private static func colorHex() {
        func rgb(_ c: NSColor?) -> [Int]? {
            guard let c = c?.usingColorSpace(.sRGB) else { return nil }
            return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
        }
        equal(rgb(NSColor(hex: "#FF8000")), [255, 128, 0], "#RRGGBB")
        equal(rgb(NSColor(hex: "ff8000")), [255, 128, 0], "lowercase without #")
        equal(rgb(NSColor(hex: "0xAAFF8000")), [255, 128, 0], "0xAARRGGBB")
        for bad in ["#12345", "#GG0000", "", "#1234567", "blue"] { equal(NSColor(hex: bad), nil, "invalid color \(bad) is rejected") }
        equal(NSColor(hex: "#1E90FF")?.hexString, "#1E90FF", "hex string round-trip")
    }

    private static func settingsMigration() {
        let hyperJ = Shortcut(keyCode: 38, flags: [.control, .option, .shift, .command])
        let rcmd = Shortcut(keyCode: nil, flags: .command, modifierKeyCode: 54)
        equal(SettingsMigration.clickShortcut(rcmd, migrated: false, newDefault: hyperJ), hyperJ, "old right ⌘ default migrates once")
        equal(SettingsMigration.clickShortcut(rcmd, migrated: true, newDefault: hyperJ), nil, "right ⌘ chosen later is kept")
        equal(SettingsMigration.clickShortcut(hyperJ, migrated: false, newDefault: hyperJ), nil, "current default needs no write")
    }

    private static func aboutMarkdown() {
        func bold(_ a: AttributedString) -> [String] {
            a.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }.map { String(a[$0.range].characters) }
        }
        let wantBold = ["Clicking", "Search", "Scrolling", "Escape"]
        let wantZhBold = ["点击", "搜索", "滚动", "Escape"]
        equal(AboutView.howItWorks.count, wantBold.count, "How-it-works line count")
        for (i, line) in AboutView.howItWorks.enumerated() where i < wantBold.count {
            let en = AboutView.markdown(line)
            check(!String(en.characters).contains("*"), "English line \(i + 1) has no literal asterisks")
            equal(bold(en), [wantBold[i]], "English line \(i + 1) bold runs")
            guard let zh = Localization.zh[line] else {
                check(false, "line \(i + 1) has a Chinese translation")
                continue
            }
            let z = AboutView.markdown(zh)
            check(!String(z.characters).contains("*"), "Chinese line \(i + 1) has no literal asterisks")
            equal(bold(z), [wantZhBold[i]], "Chinese line \(i + 1) bold runs")
        }
        equal(String(AboutView.markdown("a  b").characters), "a  b", "markdown conversion preserves whitespace")
    }

    private static func loginItem() {
        check(LoginItem.needsRegistration(wanted: true, status: .notRegistered), "enabled and never registered needs registration")
        check(LoginItem.needsRegistration(wanted: true, status: .notFound), "enabled and not found needs registration")
        check(!LoginItem.needsRegistration(wanted: true, status: .enabled), "already enabled needs no change")
        check(!LoginItem.needsRegistration(wanted: true, status: .requiresApproval), "requires approval is left to the user")
        for st in [SMAppService.Status.notRegistered, .notFound, .enabled, .requiresApproval] {
            check(!LoginItem.needsRegistration(wanted: false, status: st), "disabled never changes status \(st.rawValue) at launch")
        }
        let h = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
        check(LoginItem.isInstalledCopy(URL(fileURLWithPath: "/Users/someone/Applications/Keyrow.app/", isDirectory: true), home: h), "home Applications copy registers")
        check(LoginItem.isInstalledCopy(URL(fileURLWithPath: "/Applications/Keyrow.app", isDirectory: true), home: h), "system Applications copy registers")
        check(!LoginItem.isInstalledCopy(URL(fileURLWithPath: "/Users/someone/personal/Keyrow/build/Build/Products/Release/Keyrow.app/", isDirectory: true), home: h), "build-folder copy never registers")
        check(!LoginItem.isInstalledCopy(URL(fileURLWithPath: "/Users/someone/Applications/Old/Keyrow.app", isDirectory: true), home: h), "Applications subfolder does not count")
        check(!LoginItem.isInstalledCopy(URL(fileURLWithPath: "/Users/other/Applications/Keyrow.app", isDirectory: true), home: h), "another user's Applications does not count")
    }
}
