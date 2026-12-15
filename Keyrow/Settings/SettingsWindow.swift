import AppKit
import SwiftUI

final class SettingsWindowController: NSWindowController {
    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Keyrow Settings"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsRootView().environmentObject(Settings.shared))
        window.center()
        window.setFrameAutosaveName("SettingsWindow")
        self.init(window: window)
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, clicking, scrolling, perApp, ignoredApps, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .clicking: return "Clicking"
        case .scrolling: return "Scrolling"
        case .perApp: return "Per App"
        case .ignoredApps: return "Ignored Apps"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .clicking: return "cursorarrow.click.2"
        case .scrolling: return "scroll.fill"
        case .perApp: return "app.badge"
        case .ignoredApps: return "eye.slash.fill"
        case .about: return "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general, .ignoredApps, .about: return .gray
        case .clicking, .scrolling: return .blue
        case .perApp: return .green
        }
    }
}

struct SettingsRootView: View {
    @AppStorage("settingsPane") private var pane: SettingsPane = .general

    var body: some View {
        NavigationSplitView {
            List(selection: $pane) {
                sidebarRow(.general)
                Section {
                    sidebarRow(.clicking)
                    sidebarRow(.scrolling)
                }
                Section {
                    sidebarRow(.perApp)
                    sidebarRow(.ignoredApps)
                }
                Section { sidebarRow(.about) }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 210, max: 240)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Spacer()
                    Text(L("Keyrow")).font(.headline).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(10)
            }
        } detail: {
            Group {
                switch pane {
                case .general: GeneralSettingsView()
                case .clicking: ClickingSettingsView()
                case .scrolling: ScrollingSettingsView()
                case .perApp: PerAppSettingsView()
                case .ignoredApps: IgnoredAppsView()
                case .about: AboutView()
                }
            }
            .formStyle(.grouped)
            .frame(minWidth: 620)
        }
        .frame(minWidth: 900, minHeight: 560)
    }

    private func sidebarRow(_ p: SettingsPane) -> some View {
        Label {
            Text(L(p.title))
        } icon: {
            Image(systemName: p.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(p.tint.gradient, in: RoundedRectangle(cornerRadius: 5))
        }
        .tag(p)
    }
}

struct SettingRow<Content: View>: View {
    let title: String
    var help: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack {
            Text(title)
            if let help {
                Image(systemName: "questionmark.circle").foregroundStyle(.secondary).help(help)
            }
            Spacer()
            content()
        }
    }
}
