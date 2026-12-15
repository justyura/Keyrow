import AppKit
import Combine

enum LabelPosition: String, CaseIterable, Identifiable {
    case left, center, above
    var id: String { rawValue }
    var title: String {
        switch self {
        case .left: return "Left"
        case .center: return "Center"
        case .above: return "Above"
        }
    }
}

enum LabelTheme: String, CaseIterable, Identifiable {
    case original, dark, light
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "Original"
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }
}

/// User preferences for clicking, search and scrolling, persisted in UserDefaults.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var language: AppLanguage { didSet { d.set(language.rawValue, forKey: "language") } }
    @Published var theme: LabelTheme { didSet { d.set(theme.rawValue, forKey: "theme") } }
    @Published var labelSize: Double { didSet { d.set(labelSize, forKey: "labelSize") } }
    @Published var labelOpacity: Double { didSet { d.set(labelOpacity, forKey: "labelOpacity") } }
    @Published var accentHex: String { didSet { d.set(accentHex, forKey: "accentHex") } }
    var accentColor: NSColor { NSColor(hex: accentHex) ?? NSColor(red: 0.0, green: 0.48, blue: 1.0, alpha: 1) }
    @Published var labelBorder: Bool { didSet { d.set(labelBorder, forKey: "labelBorder") } }
    @Published var labelPosition: LabelPosition { didSet { d.set(labelPosition.rawValue, forKey: "labelPosition") } }
    @Published var launchAtLogin: Bool { didSet { d.set(launchAtLogin, forKey: "launchAtLogin"); LoginItem.set(enabled: launchAtLogin) } }
    @Published var showMenubarIcon: Bool { didSet { d.set(showMenubarIcon, forKey: "showMenubarIcon") } }
    @Published var soundEnabled: Bool { didSet { d.set(soundEnabled, forKey: "soundEnabled") } }
    @Published var soundVolume: Double { didSet { d.set(soundVolume, forKey: "soundVolume") } }

    @Published var clickShortcut: Shortcut { didSet { save(clickShortcut, "clickShortcut"); d.set(true, forKey: SettingsMigration.clickShortcutKey) } }
    @Published var autoClick: Bool { didSet { d.set(autoClick, forKey: "autoClick") } }
    @Published var chainClicks: Bool { didSet { d.set(chainClicks, forKey: "chainClicks") } }
    @Published var labelCharacters: String { didSet { labelAlphabet = Self.normalizedLabelAlphabet(labelCharacters); d.set(labelCharacters, forKey: "labelCharacters") } }
    @Published var exhaustiveBrowserLabels: Bool { didSet { d.set(exhaustiveBrowserLabels, forKey: "exhaustiveBrowserLabels") } }
    @Published var searchShortcut: Shortcut { didSet { save(searchShortcut, "searchShortcut") } }
    @Published var hideLabelsBeforeSearch: Bool { didSet { d.set(hideLabelsBeforeSearch, forKey: "hideLabelsBeforeSearch") } }

    @Published var scrollShortcut: Shortcut { didSet { save(scrollShortcut, "scrollShortcut") } }
    @Published var arrowKeysScroll: Bool { didSet { d.set(arrowKeysScroll, forKey: "arrowKeysScroll") } }
    @Published var showScrollNumbers: Bool { didSet { d.set(showScrollNumbers, forKey: "showScrollNumbers") } }
    @Published var scrollKeys: String { didSet { scrollKeyChars = Self.normalizedScrollKeys(scrollKeys); d.set(scrollKeys, forKey: "scrollKeys") } }
    @Published var scrollCommands: Bool { didSet { d.set(scrollCommands, forKey: "scrollCommands") } }
    @Published var autoDeactivation: Bool { didSet { d.set(autoDeactivation, forKey: "autoDeactivation") } }
    @Published var smoothScrolling: Bool { didSet { d.set(smoothScrolling, forKey: "smoothScrolling") } }
    @Published var scrollSpeed: Double { didSet { d.set(scrollSpeed, forKey: "scrollSpeed") } }
    @Published var dashSpeed: Double { didSet { d.set(dashSpeed, forKey: "dashSpeed") } }

    @Published var ignoredBundleIDs: [String] { didSet { d.set(ignoredBundleIDs, forKey: "ignoredBundleIDs") } }
    @Published var appOverrides: [AppOverride] { didSet { if let data = try? JSONEncoder().encode(appOverrides) { d.set(data, forKey: "appOverrides") } } }

    func effective(for app: NSRunningApplication?) -> EffectiveSettings {
        var e = EffectiveSettings(smoothScrolling: smoothScrolling, scrollSpeed: scrollSpeed, dashSpeed: dashSpeed, exhaustiveLabels: nil)
        guard let app else { return e }
        for o in appOverrides where o.matches(app) {
            if let v = o.smoothScrolling { e.smoothScrolling = v }
            if let v = o.scrollSpeed { e.scrollSpeed = v }
            if let v = o.dashSpeed { e.dashSpeed = v }
            if let v = o.exhaustiveLabels { e.exhaustiveLabels = v }
        }
        return e
    }

    static let defaultLabelCharacters = "SADFJKLEWCMPGH"
    static let defaultScrollKeys = "HJKL"
    private(set) var labelAlphabet: [Character] = []
    private(set) var scrollKeyChars: [Character] = []

    private init() {
        let d = UserDefaults.standard
        func bool(_ key: String, _ def: Bool) -> Bool { d.object(forKey: key) == nil ? def : d.bool(forKey: key) }
        func double(_ key: String, _ def: Double) -> Double { d.object(forKey: key) == nil ? def : d.double(forKey: key) }
        func string(_ key: String, _ def: String) -> String { d.string(forKey: key) ?? def }
        func shortcut(_ key: String, _ def: Shortcut) -> Shortcut {
            guard let data = d.data(forKey: key), let s = try? JSONDecoder().decode(Shortcut.self, from: data) else { return def }
            return s
        }

        language = AppLanguage(rawValue: string("language", "system")) ?? .system
        theme = LabelTheme(rawValue: string("theme", "original")) ?? .original
        labelSize = double("labelSize", 12)
        labelOpacity = double("labelOpacity", 1.0)
        accentHex = string("accentHex", "#007AFF")
        labelBorder = bool("labelBorder", false)
        labelPosition = LabelPosition(rawValue: string("labelPosition", "left")) ?? .left
        launchAtLogin = bool("launchAtLogin", false)
        showMenubarIcon = bool("showMenubarIcon", true)
        soundEnabled = bool("soundEnabled", false)
        soundVolume = double("soundVolume", 0.6)

        let hyperJ = Shortcut(keyCode: 38, flags: [.control, .option, .shift, .command])
        var click = shortcut("clickShortcut", hyperJ)
        if let migrated = SettingsMigration.clickShortcut(click, migrated: d.bool(forKey: SettingsMigration.clickShortcutKey), newDefault: hyperJ) {
            click = migrated
            if let data = try? JSONEncoder().encode(click) { d.set(data, forKey: "clickShortcut") }
            d.set(true, forKey: SettingsMigration.clickShortcutKey)
        }
        clickShortcut = click
        autoClick = bool("autoClick", true)
        chainClicks = bool("chainClicks", false)
        let configuredLabelCharacters = string("labelCharacters", Self.defaultLabelCharacters)
        labelCharacters = configuredLabelCharacters
        labelAlphabet = Self.normalizedLabelAlphabet(configuredLabelCharacters)
        exhaustiveBrowserLabels = bool("exhaustiveBrowserLabels", false)
        searchShortcut = shortcut("searchShortcut", Shortcut(keyCode: 40 /* k */, flags: .option))
        hideLabelsBeforeSearch = bool("hideLabelsBeforeSearch", true)

        scrollShortcut = shortcut("scrollShortcut", Shortcut(keyCode: 38 /* j */, flags: .option))
        arrowKeysScroll = bool("arrowKeysScroll", false)
        showScrollNumbers = bool("showScrollNumbers", true)
        let configuredScrollKeys = string("scrollKeys", Self.defaultScrollKeys)
        scrollKeys = configuredScrollKeys
        scrollKeyChars = Self.normalizedScrollKeys(configuredScrollKeys)
        scrollCommands = bool("scrollCommands", true)
        autoDeactivation = bool("autoDeactivation", false)
        smoothScrolling = bool("smoothScrolling", true)
        scrollSpeed = double("scrollSpeed", 3)
        dashSpeed = double("dashSpeed", 6)

        ignoredBundleIDs = d.stringArray(forKey: "ignoredBundleIDs") ?? []
        appOverrides = d.data(forKey: "appOverrides").flatMap { try? JSONDecoder().decode([AppOverride].self, from: $0) } ?? []
    }

    private func save(_ s: Shortcut, _ key: String) {
        if let data = try? JSONEncoder().encode(s) { d.set(data, forKey: key) }
    }

    private static func normalizedLabelAlphabet(_ raw: String) -> [Character] {
        var seen = Set<Character>()
        var out: [Character] = []
        for ch in raw.uppercased() where ch.isLetter || ch.isNumber {
            if seen.insert(ch).inserted { out.append(ch) }
        }
        return out.count >= 2 ? out : Array(defaultLabelCharacters)
    }

    private static func normalizedScrollKeys(_ raw: String) -> [Character] {
        let chars = Array(raw.uppercased())
        return chars.count == 4 ? chars : Array(defaultScrollKeys)
    }
}

/// One-shot migration of the original right-⌘ click shortcut to Hyper+J.
enum SettingsMigration {
    static let clickShortcutKey = "didMigrateClickShortcutV2"
    static let oldClickShortcut = Shortcut(keyCode: nil, flags: .command, modifierKeyCode: 54)

    static func clickShortcut(_ stored: Shortcut, migrated: Bool, newDefault: Shortcut) -> Shortcut? {
        !migrated && stored == oldClickShortcut ? newDefault : nil
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        if h.lowercased().hasPrefix("0x") { h.removeFirst(2) }
        if h.count == 8 { h = String(h.dropFirst(2)) }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#007AFF" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
