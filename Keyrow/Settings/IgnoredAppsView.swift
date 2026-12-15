import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct IgnoredAppsView: View {
    @EnvironmentObject private var settings: Settings

    private struct AppInfo: Identifiable {
        let id: String
        let name: String
        let icon: NSImage
    }

    private var apps: [AppInfo] {
        settings.ignoredBundleIDs.map { bid in
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                return AppInfo(id: bid, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                               icon: NSWorkspace.shared.icon(forFile: url.path))
            }
            return AppInfo(id: bid, name: bid, icon: NSWorkspace.shared.icon(for: .application))
        }
    }

    var body: some View {
        Form {
            Section(L("Ignored Applications")) {
                VStack(spacing: 12) {
                    if apps.isEmpty {
                        Text(L("Keyrow shortcuts are disabled while an ignored app is in front."))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 12)], spacing: 16) {
                            ForEach(apps) { app in
                                VStack(spacing: 4) {
                                    ZStack(alignment: .topTrailing) {
                                        Image(nsImage: app.icon).resizable().frame(width: 48, height: 48)
                                        Button {
                                            settings.ignoredBundleIDs.removeAll { $0 == app.id }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .symbolRenderingMode(.palette)
                                                .foregroundStyle(.white, .red)
                                        }
                                        .buttonStyle(.plain)
                                        .offset(x: 6, y: -6)
                                        .help(L("Remove"))
                                    }
                                    Text(app.name).font(.caption).lineLimit(1)
                                }
                                .frame(width: 84)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
                        .padding(.top, 8)
                    }
                    Divider()
                    Button {
                        selectApps()
                    } label: {
                        Label(L("Select Apps"), systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func selectApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Ignore"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bid = Bundle(url: url)?.bundleIdentifier, !settings.ignoredBundleIDs.contains(bid) {
                settings.ignoredBundleIDs.append(bid)
            }
        }
    }
}
