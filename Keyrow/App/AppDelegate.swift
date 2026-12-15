import AppKit
import Carbon.HIToolbox
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let modeNotification = Notification.Name("com.yura.keyrow.mode")

    private let settings = Settings.shared
    private let modes = ModeController()
    private var tap: EventTap?
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindowController?
    private var permissionTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var modifierOnly = ModifierOnlyTracker()
    private var swallowedPress = SwallowedPress()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("launched, trusted=\(Permissions.isTrusted)")
        LoginItem.reconcileAtLaunch(wanted: settings.launchAtLogin)
        installMainMenu()
        setupStatusItem()
        settings.$showMenubarIcon.sink { [weak self] show in self?.statusItem?.isVisible = show }.store(in: &cancellables)
        settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.rebuildMenu() }.store(in: &cancellables)

        DistributedNotificationCenter.default().addObserver(forName: Self.modeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let raw = note.object as? String, let command = ModeCommand(rawValue: raw), !self.frontmostIsIgnored else { return }
            switch command {
            case .clicking: self.modes.toggleClicking()
            case .search: self.modes.toggleSearch()
            case .scrolling: self.modes.toggleScrolling()
            }
        }

        // A mouse click or scroll while modifiers are held makes them a chord, not a modifier-only shortcut.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] event in
            if MouseSimulator.isSynthesized(event) { return }
            if event.type == .scrollWheel,
               !ModifierOnlyTracker.isUserScroll(phase: event.phase, momentumPhase: event.momentumPhase) { return }
            self?.modifierOnly.cancel()
        }

        if Permissions.isTrusted {
            startTap()
        } else {
            Permissions.requestIfNeeded()
            showSettings()
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
                guard Permissions.isTrusted else { return }
                t.invalidate()
                self?.startTap()
            }
        }
        if !UserDefaults.standard.bool(forKey: "didShowSettingsOnce") {
            UserDefaults.standard.set(true, forKey: "didShowSettingsOnce")
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    /// A menu-bar-less app still needs a main menu for ⌘W / ⌘M / ⌘Q / ⌘C / ⌘V to work in its windows.
    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let app = NSMenu()
        app.addItem(withTitle: L("Settings…"), action: #selector(menuSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Keyrow", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: L("Quit Keyrow"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: Selector(("cut:")), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: Selector(("copy:")), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: Selector(("paste:")), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: Selector(("selectAll:")), keyEquivalent: "a")
        editItem.submenu = edit
        let windowItem = NSMenuItem(); main.addItem(windowItem)
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = window
        NSApp.mainMenu = main
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Keyrow")
        item.isVisible = settings.showMenubarIcon
        statusItem = item
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ shortcut: Shortcut, _ action: Selector) {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: "")
            mi.target = self
            if !shortcut.isEmpty {
                mi.attributedTitle = NSAttributedString(string: "\(title)\t\(shortcut.displayString)")
            }
            menu.addItem(mi)
        }
        add(L("Clicking"), settings.clickShortcut, #selector(menuClicking))
        add(L("Search"), settings.searchShortcut, #selector(menuSearch))
        add(L("Scrolling"), settings.scrollShortcut, #selector(menuScrolling))
        menu.addItem(.separator())
        if !Permissions.isTrusted {
            let mi = NSMenuItem(title: L("Grant Accessibility Access…"), action: #selector(menuPermissions), keyEquivalent: "")
            mi.target = self
            menu.addItem(mi)
        }
        let s = NSMenuItem(title: L("Settings…"), action: #selector(menuSettings), keyEquivalent: ",")
        s.target = self
        menu.addItem(s)
        menu.addItem(.separator())
        let q = NSMenuItem(title: L("Quit Keyrow"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(q)
        statusItem?.menu = menu
    }

    @objc private func menuClicking() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.modes.toggleClicking() } }
    @objc private func menuSearch() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.modes.toggleSearch() } }
    @objc private func menuScrolling() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.modes.toggleScrolling() } }
    @objc private func menuPermissions() { Permissions.requestIfNeeded(); Permissions.openSystemSettings() }
    @objc private func menuSettings() { showSettings() }

    func showSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController() }
        settingsWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.window?.makeKeyAndOrderFront(nil)
    }

    private func startTap() {
        guard tap == nil else { return }
        let t = EventTap { [weak self] event, type in
            self?.handle(event: event, type: type) ?? false
        }
        if t.start() { tap = t }
        Log.write("event tap \(tap == nil ? "FAILED" : "started"), trusted=\(Permissions.isTrusted)")
        rebuildMenu()
    }

    private var frontmostIsIgnored: Bool {
        guard let front = FrontApplication.current(), let bid = front.bundleIdentifier else { return false }
        return settings.ignoredBundleIDs.contains(bid)
    }

    /// Returns true to swallow the event.
    private func handle(event: CGEvent, type: CGEventType) -> Bool {
        if ShortcutRecorder.isRecording {
            if NSApp.isActive { return false }
            ShortcutRecorder.isRecording = false
        }
        guard type == .keyDown || type == .keyUp || type == .flagsChanged else { return false }
        let key = KeyEvent(event: event, type: type)

        if type == .flagsChanged {
            if modes.isActive { _ = modes.handle(key) }
            handleModifierOnly(flags: key.flags, modifierKeyCode: key.keyCode)
            return false
        }

        if swallowedPress.swallows(key) {
            if type == .keyDown { modifierOnly.cancel() }
            return true
        }

        if modes.isActive {
            if type == .keyDown, !key.isRepeat {
                if settings.clickShortcut.matches(keyCode: key.keyCode, flags: key.flags) { modes.toggleClicking(); return swallowRestOfPress(key) }
                if settings.searchShortcut.matches(keyCode: key.keyCode, flags: key.flags) { modes.toggleSearch(); return swallowRestOfPress(key) }
                if settings.scrollShortcut.matches(keyCode: key.keyCode, flags: key.flags) { modes.toggleScrolling(); return swallowRestOfPress(key) }
            }
            if modes.handle(key) {
                if type == .keyDown, !key.isRepeat, !modes.isActive { swallowRestOfPress(key) }
                return true
            }
        } else if type == .keyDown {
            modifierOnly.cancel()
            if !key.isRepeat {
                if settings.clickShortcut.matches(keyCode: key.keyCode, flags: key.flags) {
                    guard !frontmostIsIgnored else { return false }
                    modes.toggleClicking(); return swallowRestOfPress(key)
                }
                if settings.searchShortcut.matches(keyCode: key.keyCode, flags: key.flags) {
                    guard !frontmostIsIgnored else { return false }
                    modes.toggleSearch(); return swallowRestOfPress(key)
                }
                if settings.scrollShortcut.matches(keyCode: key.keyCode, flags: key.flags) {
                    guard !frontmostIsIgnored else { return false }
                    modes.toggleScrolling(); return swallowRestOfPress(key)
                }
            }
        }
        return false
    }

    /// Once Keyrow consumes a keyDown, its auto-repeat and release must not leak into the app.
    @discardableResult
    private func swallowRestOfPress(_ key: KeyEvent) -> Bool {
        swallowedPress.hold(key)
        modifierOnly.cancel()
        return true
    }

    private func handleModifierOnly(flags: NSEvent.ModifierFlags, modifierKeyCode: UInt16) {
        let shortcuts = [settings.clickShortcut, settings.searchShortcut, settings.scrollShortcut].filter(\.isModifierOnly)
        guard let c = modifierOnly.handle(flags: flags, keyCode: modifierKeyCode, shortcuts: shortcuts), !frontmostIsIgnored else { return }
        if c == settings.clickShortcut { modes.toggleClicking() }
        else if c == settings.searchShortcut { modes.toggleSearch() }
        else if c == settings.scrollShortcut { modes.toggleScrolling() }
    }
}

/// The rest of a key press whose keyDown Keyrow acted on. Repeats are swallowed and so is the release.
/// A fresh press of the key means its release went missing, so it ends the press too and is left alone.
struct SwallowedPress {
    private(set) var keyCode: UInt16?

    mutating func hold(_ key: KeyEvent) { keyCode = key.keyCode }

    mutating func swallows(_ key: KeyEvent) -> Bool {
        guard let held = keyCode, key.keyCode == held else { return false }
        switch key.type {
        case .keyDown where key.isRepeat: return true
        case .keyDown: keyCode = nil; return false
        case .keyUp: keyCode = nil; return true
        default: return false
        }
    }
}

/// A modifier-only shortcut fires when its exact modifier set is pressed and released without another
/// key, click, scroll or extra modifier in between.
struct ModifierOnlyTracker {
    private static let modifierKeys: [UInt16: NSEvent.ModifierFlags] = [
        54: .command, 55: .command, 58: .option, 61: .option,
        56: .shift, 60: .shift, 59: .control, 62: .control, 63: .function,
    ]

    private(set) var candidate: Shortcut?
    private(set) var cancelled = false
    private(set) var held: NSEvent.ModifierFlags = []
    private var seen: NSEvent.ModifierFlags = []
    private var keys: Set<UInt16> = []

    mutating func cancel() { cancelled = true }

    mutating func handle(flags: NSEvent.ModifierFlags, keyCode: UInt16, shortcuts: [Shortcut]) -> Shortcut? {
        let flags = flags.intersection(Shortcut.relevantFlags)
        if held.isEmpty { reset() }
        let own = (Self.modifierKeys[keyCode] ?? []).intersection(Shortcut.relevantFlags)
        if !flags.symmetricDifference(held).subtracting(own).isEmpty { cancelled = true }
        held = flags
        seen.formUnion(flags)
        keys.insert(keyCode)
        if !flags.isEmpty {
            if flags == seen, let match = shortcuts.first(where: { $0.matchesModifierOnly(flags: flags, modifierKeyCode: keyCode) }) {
                candidate = match
            }
            return nil
        }
        defer { reset() }
        guard let c = candidate, !cancelled, c.flags == seen else { return nil }
        if let side = c.modifierKeyCode, keys != [side] { return nil }
        return c
    }

    private mutating func reset() {
        candidate = nil; cancelled = false; seen = []; keys = []
    }

    static func isUserScroll(phase: NSEvent.Phase, momentumPhase: NSEvent.Phase) -> Bool {
        guard momentumPhase.isEmpty else { return false }
        return phase.isEmpty || !phase.isDisjoint(with: [.began, .changed])
    }
}
