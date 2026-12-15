import AppKit
import SwiftUI

/// A click-to-record shortcut field. Supports modifier-only shortcuts
/// (press and release modifiers without another key).
struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut
    @State private var recording = false
    @State private var pendingFlags: NSEvent.ModifierFlags = []
    @State private var pendingModifierKeys: Set<UInt16> = []
    @State private var monitor: Any?
    @State private var resignObserver: Any?

    /// Checked by the global event tap so the shortcut being recorded doesn't fire.
    static var isRecording = false

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            HStack(spacing: 4) {
                if recording {
                    Text(pendingFlags.isEmpty ? "Type shortcut…" : Shortcut(keyCode: nil, flags: pendingFlags, modifierKeyCode: pendingModifierKeys.count == 1 ? pendingModifierKeys.first : nil).displayString)
                        .foregroundStyle(.secondary)
                } else {
                    Text(shortcut.isEmpty ? "None" : shortcut.displayString)
                }
            }
            .font(.system(size: 13, design: .rounded))
            .frame(minWidth: 140)
            .frame(height: 22)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(recording ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: recording ? 2 : 1))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L("Clear")) { shortcut = Shortcut(keyCode: nil, flags: []) }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        pendingFlags = []
        pendingModifierKeys = []
        ShortcutRecorder.isRecording = true
        // Switching away from the settings window also cancels recording.
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { _ in stop() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]) { event in
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                // Clicking anywhere cancels recording (the click itself still goes through).
                stop()
                return event
            }
            let flags = event.modifierFlags.intersection(Shortcut.relevantFlags)
            if event.type == .flagsChanged {
                if flags.isEmpty, !pendingFlags.isEmpty {
                    // Modifier-only shortcut: all modifiers released without a key.
                    // A single modifier key is recorded side-specifically (e.g. right ⌘ only).
                    let side = pendingModifierKeys.count == 1 ? pendingModifierKeys.first : nil
                    shortcut = Shortcut(keyCode: nil, flags: pendingFlags, modifierKeyCode: side)
                    stop()
                } else if !flags.isEmpty {
                    pendingFlags = flags.union(pendingFlags)
                    pendingModifierKeys.insert(event.keyCode)
                }
                return nil
            }
            if event.keyCode == 53, flags.isEmpty { stop(); return nil } // Escape cancels
            if event.keyCode == 51, flags.isEmpty { shortcut = Shortcut(keyCode: nil, flags: []); stop(); return nil } // ⌫ clears
            shortcut = Shortcut(keyCode: event.keyCode, flags: flags)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        ShortcutRecorder.isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
    }
}
