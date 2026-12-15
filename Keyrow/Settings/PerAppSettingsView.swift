import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PerAppSettingsView: View {
    @EnvironmentObject private var settings: Settings

    var body: some View {
        Form {
            Section(L("Per-app overrides")) {
                Text(L("Override scrolling and label settings for specific apps. Unset fields inherit the global setting."))
                    .foregroundStyle(.secondary).font(.callout)
                if settings.appOverrides.isEmpty {
                    Text(L("No overrides yet.")).foregroundStyle(.secondary)
                }
                ForEach($settings.appOverrides) { $o in
                    AppOverrideRow(override: $o) { settings.appOverrides.removeAll { $0.id == o.id } }
                }
                Button { addApp() } label: { Label(L("Add App…"), systemImage: "plus") }
            }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bid = Bundle(url: url)?.bundleIdentifier, !settings.appOverrides.contains(where: { $0.app == bid }) else { continue }
            settings.appOverrides.append(AppOverride(app: bid))
        }
    }
}

struct AppOverrideRow: View {
    @Binding var override: AppOverride
    var onDelete: () -> Void

    private var icon: NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: override.app) { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSWorkspace.shared.icon(for: .application)
    }

    private var name: String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: override.app) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return override.app
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
                Text(name).font(.headline)
                Text(override.app).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { onDelete() } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                tri(L("Smooth scrolling"), $override.smoothScrolling, on: L("On"), off: L("Off"))
                tri(L("Labels"), $override.exhaustiveLabels, on: L("Exhaustive"), off: L("Fast"))
            }
            HStack(spacing: 16) {
                speed(L("Scroll speed"), $override.scrollSpeed)
                speed(L("Dash speed"), $override.dashSpeed)
            }
        }
        .padding(.vertical, 4)
    }

    private func tri(_ title: String, _ value: Binding<Bool?>, on: String, off: String) -> some View {
        HStack(spacing: 6) {
            Text(title).frame(width: 110, alignment: .leading)
            Picker("", selection: Binding(get: { value.wrappedValue.map { $0 ? 1 : 2 } ?? 0 },
                                          set: { value.wrappedValue = $0 == 0 ? nil : $0 == 1 })) {
                Text(L("Inherit")).tag(0); Text(on).tag(1); Text(off).tag(2)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 200)
        }
    }

    private func speed(_ title: String, _ value: Binding<Double?>) -> some View {
        HStack(spacing: 6) {
            Text(title).frame(width: 110, alignment: .leading)
            Toggle("", isOn: Binding(get: { value.wrappedValue != nil }, set: { value.wrappedValue = $0 ? 3 : nil })).labelsHidden()
            Slider(value: Binding(get: { value.wrappedValue ?? 3 }, set: { value.wrappedValue = $0 }), in: 1...10, step: 1)
                .frame(width: 140).disabled(value.wrappedValue == nil)
            Text(value.wrappedValue.map { "\(Int($0))" } ?? "–").monospacedDigit().frame(width: 20)
        }
    }
}
