import SwiftUI

struct AboutView: View {
    /// The 'How it works' lines (English keys of `Localization.zh`); they use **bold** markdown.
    static let howItWorks = [
        "**Clicking** – press the shortcut, type the label shown next to any element to click it.",
        "**Search** – press the search shortcut, type part of an element's name, press Return.",
        "**Scrolling** – press the scroll shortcut, then use the scroll keys; numbers switch areas.",
        "**Escape** leaves any mode. Pressing the mode's shortcut again also toggles it off.",
    ]

    /// Inline markdown (bold, italics, code) of an already-localized string. `Text(String)` shows a
    /// String verbatim, so `L(...)` results would keep their literal asterisks. Falls back to the
    /// plain text if it does not parse.
    static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Keyrow")).font(.title2).bold()
                        Text(String(format: L("Version %@"), version)).foregroundStyle(.secondary)
                        Text(L("Keyboard-driven clicking and scrolling for macOS.")).font(.callout)
                    }
                }
                .padding(.vertical, 8)
            }
            Section(L("How it works")) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Self.howItWorks, id: \.self) { line in
                        Text(Self.markdown(L(line)))
                    }
                }
                .font(.callout)
            }
            Section(L("Status")) {
                SettingRow(title: L("Accessibility access")) {
                    if Permissions.isTrusted {
                        Label(L("Granted"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button(L("Grant…")) { Permissions.requestIfNeeded(); Permissions.openSystemSettings() }
                    }
                }
            }
        }
    }
}
