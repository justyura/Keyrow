import SwiftUI

struct ClickingSettingsView: View {
    @EnvironmentObject private var settings: Settings

    var body: some View {
        Form {
            Section(L("Clicking")) {
                SettingRow(title: L("Shortcut")) { ShortcutRecorder(shortcut: $settings.clickShortcut) }
                SettingRow(title: L("Automatic click"), help: L("Click as soon as a label is fully typed. When off, press Return to click.")) {
                    Toggle("", isOn: $settings.autoClick).labelsHidden()
                }
                SettingRow(title: L("Chain clicks"), help: L("Re-activate clicking mode after each click so you can keep clicking without pressing the shortcut again.")) {
                    Toggle("", isOn: $settings.chainClicks).labelsHidden()
                }
            }
            Section(L("Labels")) {
                SettingRow(title: L("Label characters")) {
                    TextField("", text: $settings.labelCharacters, prompt: Text(Settings.defaultLabelCharacters))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 280)
                        .onChange(of: settings.labelCharacters) { _, new in
                            let cleaned = String(new.uppercased().filter { $0.isLetter || $0.isNumber })
                            if cleaned != new { settings.labelCharacters = cleaned }
                        }
                }
                SettingRow(title: L("Label position"), help: L("Left: at the element's left edge. Center: over the element. Above: floating above the element (clicks still land on the element).")) {
                    Picker("", selection: $settings.labelPosition) {
                        ForEach(LabelPosition.allCases) { Text(L($0.title)).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 240)
                }
                SettingRow(title: L("Label opacity")) {
                    HStack { Slider(value: $settings.labelOpacity, in: 0.3...1).frame(width: 220); Text("\(Int(settings.labelOpacity * 100))%").monospacedDigit().frame(width: 44, alignment: .trailing) }
                }
                SettingRow(title: L("Black border")) {
                    Toggle("", isOn: $settings.labelBorder).labelsHidden()
                }
                SettingRow(title: L("Browser labels"), help: L("Fast only labels links, buttons and inputs. Exhaustive also checks every element for a press action, which finds more targets but is slower.")) {
                    Picker("", selection: $settings.exhaustiveBrowserLabels) {
                        Text(L("Fast")).tag(false)
                        Text(L("Exhaustive")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 220)
                }
            }
            Section(L("Modifiers")) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Hold a modifier while typing the label:")).foregroundStyle(.secondary)
                    Text(L("⇧ right click · ⌘ double click · ⌥ middle click · ⌃ move cursor only"))
                }
                .font(.callout)
            }
            Section(L("Search")) {
                SettingRow(title: L("Search shortcut")) { ShortcutRecorder(shortcut: $settings.searchShortcut) }
                SettingRow(title: L("Hide labels before search"), help: L("Only show elements once you start typing a query.")) {
                    Toggle("", isOn: $settings.hideLabelsBeforeSearch).labelsHidden()
                }
            }
        }
    }
}
