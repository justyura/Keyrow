import AppKit

/// Per-application overrides. `nil` fields inherit the global setting.
struct AppOverride: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Bundle identifier (preferred) or the app's display name.
    var app: String
    var smoothScrolling: Bool?
    var scrollSpeed: Double?
    var dashSpeed: Double?
    var exhaustiveLabels: Bool?

    func matches(_ running: NSRunningApplication) -> Bool {
        if let bid = running.bundleIdentifier, bid.caseInsensitiveCompare(app) == .orderedSame { return true }
        if let name = running.localizedName, name.caseInsensitiveCompare(app) == .orderedSame { return true }
        return false
    }

    /// Fields set in `other` win.
    func merged(with other: AppOverride) -> AppOverride {
        var r = self
        if let v = other.smoothScrolling { r.smoothScrolling = v }
        if let v = other.scrollSpeed { r.scrollSpeed = v }
        if let v = other.dashSpeed { r.dashSpeed = v }
        if let v = other.exhaustiveLabels { r.exhaustiveLabels = v }
        return r
    }

    var isEmpty: Bool { smoothScrolling == nil && scrollSpeed == nil && dashSpeed == nil && exhaustiveLabels == nil }

    var summary: String {
        var parts: [String] = []
        if let v = smoothScrolling { parts.append("smooth \(v ? "on" : "off")") }
        if let v = scrollSpeed { parts.append("scroll \(Int(v))") }
        if let v = dashSpeed { parts.append("dash \(Int(v))") }
        if let v = exhaustiveLabels { parts.append(v ? "exhaustive labels" : "fast labels") }
        return parts.joined(separator: " · ")
    }
}

/// The settings that apply to one activation, after per-app overrides.
struct EffectiveSettings {
    var smoothScrolling: Bool
    var scrollSpeed: Double
    var dashSpeed: Double
    var exhaustiveLabels: Bool?   // nil → decide by app type (browser: setting, native: exhaustive)
}
