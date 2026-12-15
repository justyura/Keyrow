import AppKit

enum ModeCommand: String {
    case clicking, search, scrolling

    init?(argument: String) {
        switch argument {
        case "--clicking": self = .clicking
        case "--search": self = .search
        case "--scrolling": self = .scrolling
        default: return nil
        }
    }
}

let cliArgs = CommandLine.arguments
// Runs before NSApplication starts and does not touch the running session.
if cliArgs.contains("--selftest") {
    exit(SelfTest.run() ? 0 : 1)
}
if let argument = cliArgs.dropFirst().first, let command = ModeCommand(argument: argument) {
    DistributedNotificationCenter.default().postNotificationName(AppDelegate.modeNotification, object: command.rawValue, deliverImmediately: true)
    exit(0)
}
if let i = cliArgs.firstIndex(of: "--scan-scroll"), i + 1 < cliArgs.count {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: cliArgs[i + 1]).first else { print("not running: \(cliArgs[i + 1])"); exit(1) }
    let areas = ElementScanner(options: ElementScanner.Options()).scanScrollAreas(app: app)
    print("\(areas.count) scroll areas")
    for a in areas { print("  \(Int(a.frame.minX)),\(Int(a.frame.minY)) \(Int(a.frame.width))x\(Int(a.frame.height))") }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
