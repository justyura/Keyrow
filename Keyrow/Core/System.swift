import AppKit
import ServiceManagement
import ApplicationServices

enum Permissions {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestIfNeeded() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum LoginItem {
    /// Every SMAppService call is an XPC round trip: they run here, in order, never on the main thread.
    /// Serial, so a toggle made after launch always lands after the launch-time reconcile.
    private static let queue = DispatchQueue(label: "com.yura.keyrow.loginitem", qos: .utility)

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(enabled: Bool) {
        queue.async { apply(enabled: enabled) }
    }

    private static func apply(enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Keyrow: login item change failed: \(error)")
        }
    }

    /// At launch: the setting can be on without a registration — the installer writes it with
    /// `defaults write`, and Settings.init never runs `didSet` — so register then. Only that direction:
    /// `.requiresApproval` is the user's System Settings switch, and an off setting never removes a
    /// login item added some other way. Only an installed copy registers itself, so running a build
    /// from the build folder never points the login item at a copy `make install` deletes.
    static func reconcileAtLaunch(wanted: Bool, bundleURL: URL = Bundle.main.bundleURL) {
        guard wanted, isInstalledCopy(bundleURL) else { return }
        queue.async {
            let status = SMAppService.mainApp.status
            guard needsRegistration(wanted: wanted, status: status) else { return }
            Log.write("login item: launch at login is on but not registered (status \(status.rawValue)), registering")
            apply(enabled: true)
        }
    }

    /// `.notFound` is what macOS reports for a main app that was never registered.
    static func needsRegistration(wanted: Bool, status: SMAppService.Status) -> Bool {
        wanted && (status == .notRegistered || status == .notFound)
    }

    /// The app bundle sits directly in /Applications or ~/Applications.
    static func isInstalledCopy(_ bundleURL: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let dir = bundleURL.standardizedFileURL.deletingLastPathComponent().path
        return dir == "/Applications" || dir == home.standardizedFileURL.appendingPathComponent("Applications").path
    }
}

enum SoundPlayer {
    private static var cache: [String: NSSound] = [:]

    static func play(_ name: String) {
        let s = Settings.shared
        guard s.soundEnabled else { return }
        let sound: NSSound
        if let cached = cache[name] { sound = cached }
        else if let loaded = NSSound(named: NSSound.Name(name)) { cache[name] = loaded; sound = loaded }
        else { return }
        sound.volume = Float(s.soundVolume)
        sound.stop()
        sound.play()
    }

    static func click() { play("Pop") }
    static func warning() { play("Tink") }
}

enum Geometry {
    /// Height of the primary display, used to convert between Quartz (top-left origin)
    /// and Cocoa (bottom-left origin) coordinates.
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func cocoaRect(fromQuartz r: CGRect, primaryHeight height: CGFloat? = nil) -> CGRect {
        CGRect(x: r.minX, y: (height ?? primaryHeight) - r.maxY, width: r.width, height: r.height)
    }

    static func quartzPoint(fromCocoa p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: primaryHeight - p.y)
    }

    /// Union of all screens, in Quartz coordinates.
    static var quartzDesktop: CGRect {
        NSScreen.screens.reduce(CGRect.null) { $0.union(cocoaRect(fromQuartz: $1.frame)) }
    }
}

/// Appends diagnostics to ~/Library/Logs/Keyrow.log (and the unified log).
enum Log {
    private static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Keyrow.log")
    private static let queue = DispatchQueue(label: "com.yura.keyrow.log")
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f }()

    static func write(_ message: String) {
        NSLog("Keyrow: %@", message)
        let line = "\(fmt.string(from: Date())) \(message)\n"
        queue.async {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
            } else {
                try? line.data(using: .utf8)!.write(to: url)
            }
        }
    }
}
