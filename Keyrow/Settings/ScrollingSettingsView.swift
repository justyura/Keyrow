import SwiftUI

struct ScrollingSettingsView: View {
    @EnvironmentObject private var settings: Settings

    var body: some View {
        Form {
            Section(L("Scrolling")) {
                SettingRow(title: L("Shortcut")) { ShortcutRecorder(shortcut: $settings.scrollShortcut) }
                SettingRow(title: L("Arrow keys"), help: L("Select: arrow keys switch between scroll areas. Scroll: arrow keys scroll the active area.")) {
                    Picker("", selection: $settings.arrowKeysScroll) {
                        Text(L("Select")).tag(false)
                        Text(L("Scroll")).tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 160)
                }
                SettingRow(title: L("Show scroll area numbers"), help: L("Press a number to switch to that scroll area.")) {
                    Toggle("", isOn: $settings.showScrollNumbers).labelsHidden()
                }
                SettingRow(title: L("Scroll keys"), help: L("Four keys for left, down, up, right.")) {
                    TextField("", text: $settings.scrollKeys, prompt: Text(Settings.defaultScrollKeys))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 280)
                        .onChange(of: settings.scrollKeys) { _, new in
                            let cleaned = String(new.uppercased().filter { $0.isLetter }.prefix(4))
                            if cleaned != new { settings.scrollKeys = cleaned }
                        }
                }
                SettingRow(title: L("Scroll commands"), help: L("d half page down · u half page up · gg top · G bottom · Space page down")) {
                    Toggle("", isOn: $settings.scrollCommands).labelsHidden()
                }
                SettingRow(title: L("Auto deactivation"), help: L("Leave scroll mode when you click the mouse or switch apps.")) {
                    Toggle("", isOn: $settings.autoDeactivation).labelsHidden()
                }
            }
            Section(L("Speed")) {
                SettingRow(title: L("Smooth scrolling"), help: L("Scroll continuously while a key is held, with inertia on release. Off = one step per key press. Can be overridden per app.")) {
                    Toggle("", isOn: $settings.smoothScrolling).labelsHidden()
                }
                SettingRow(title: L("Scroll speed")) { speedSlider($settings.scrollSpeed) }
                SettingRow(title: L("Dash speed"), help: L("Speed while holding ⇧ with a scroll key.")) { speedSlider($settings.dashSpeed) }
            }
        }
    }

    private func speedSlider(_ value: Binding<Double>) -> some View {
        HStack {
            Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
            Slider(value: value, in: 1...10, step: 1).frame(width: 220)
            Image(systemName: "hare.fill").foregroundStyle(.secondary)
        }
    }
}
