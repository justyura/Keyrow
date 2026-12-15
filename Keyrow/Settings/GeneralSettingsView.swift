import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var settings: Settings
    @State private var trusted = Permissions.isTrusted
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            if !trusted {
                Section {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Accessibility access required")).font(.headline)
                            Text(L("Keyrow needs Accessibility permission to read the screen and control the mouse."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("Open System Settings")) { Permissions.requestIfNeeded(); Permissions.openSystemSettings() }
                    }
                }
            }
            Section(L("Appearance")) {
                SettingRow(title: L("Language")) {
                    Picker("", selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().frame(width: 160)
                }
                SettingRow(title: L("Theme")) {
                    HStack(spacing: 14) {
                        ForEach(LabelTheme.allCases) { theme in
                            ThemeSwatch(theme: theme, selected: settings.theme == theme)
                                .onTapGesture { settings.theme = theme }
                        }
                    }
                }
                SettingRow(title: L("Label size")) {
                    HStack {
                        Text("A").font(.system(size: 10))
                        Slider(value: $settings.labelSize, in: 9...18, step: 1).frame(width: 220)
                        Text("A").font(.system(size: 16))
                    }
                }
            }
            Section(L("Application")) {
                SettingRow(title: L("Launch on login"), help: L("Start Keyrow automatically when you log in.")) {
                    Toggle("", isOn: $settings.launchAtLogin).labelsHidden()
                }
                SettingRow(title: L("Show menubar icon"), help: L("Hide the icon to keep your menu bar tidy. Re-open settings by launching Keyrow again.")) {
                    Toggle("", isOn: $settings.showMenubarIcon).labelsHidden()
                }
            }
            Section(L("Sound Effects")) {
                SettingRow(title: L("Enable sound effects")) {
                    Toggle("", isOn: $settings.soundEnabled).labelsHidden()
                }
                SettingRow(title: L("Volume")) {
                    HStack {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $settings.soundVolume, in: 0...1).frame(width: 220)
                        Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                    }
                    .disabled(!settings.soundEnabled)
                }
            }
        }
        .onReceive(timer) { _ in trusted = Permissions.isTrusted }
    }
}

struct ThemeSwatch: View {
    let theme: LabelTheme
    let selected: Bool

    private var background: some ShapeStyle {
        switch theme {
        case .original: return AnyShapeStyle(LinearGradient(colors: [.black, Color(red: 0.1, green: 0.2, blue: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
        case .dark: return AnyShapeStyle(LinearGradient(colors: [.purple, .blue, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
        case .light: return AnyShapeStyle(LinearGradient(colors: [.orange, .pink, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    private var labelBG: Color {
        switch theme {
        case .original: return Color(red: 1.0, green: 0.89, blue: 0.30)
        case .dark: return Color(white: 0.12)
        case .light: return .white
        }
    }

    private var labelFG: Color { theme == .dark ? .white : .black }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(background).frame(width: 72, height: 56)
                Text("KR")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(labelFG)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(labelBG, in: RoundedRectangle(cornerRadius: 4))
            }
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
            Text(L(theme.title)).font(.caption).foregroundStyle(selected ? .primary : .secondary)
        }
        .contentShape(Rectangle())
    }
}
