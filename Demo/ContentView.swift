import AppKit
import MarkdownEditing
import SwiftUI

struct ContentView: View {
    @ObservedObject var document: DemoDocument
    @ObservedObject private var preferences = DemoPreferences.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text(document.windowTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 12)
                labeledPopup(
                    "Focus",
                    selection: focusBinding,
                    help: "Dim everything except the current sentence or paragraph"
                ) {
                    ForEach(MarkdownFocusMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                labeledPopup(
                    "Typewriter",
                    selection: typewriterBinding,
                    help: "Keep the caret line at the top (20%), middle, or bottom (20%) of the view"
                ) {
                    ForEach(MarkdownTypewriterMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Menu {
                    Button("Ref Link") {
                        document.magicReference()
                    }
                    .help("Magic reference link (F6 / ⌃⌘R)")
                    Button("Footnote") {
                        document.magicFootnote()
                    }
                    .help("Magic footnote (F7 / ⌃⌘F)")
                } label: {
                    Text("Insert")
                }
                .menuStyle(.borderedButton)
                .fixedSize()
                .help("Reference link or footnote")
                settingsButton
                Text(document.isDirty ? "Unsaved" : "Saved")
                    .font(.caption)
                    .foregroundStyle(document.isDirty ? .orange : .secondary)
                    .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)

            MarkdownEditorView(document: document)
                .accessibilityElement(children: .contain)
        }
        .navigationTitle(document.windowTitle)
        .focusedObject(document)
    }

    private var focusBinding: Binding<MarkdownFocusMode> {
        Binding(
            get: { preferences.focusMode },
            set: { preferences.focusMode = $0 }
        )
    }

    private var typewriterBinding: Binding<MarkdownTypewriterMode> {
        Binding(
            get: { preferences.typewriterMode },
            set: { preferences.typewriterMode = $0 }
        )
    }

    /// AppKit’s `showSettingsWindow:` accepts the click and does not present the SwiftUI
    /// Settings scene. `openSettings` is the scene action the gear has to call.
    @ViewBuilder
    private var settingsButton: some View {
        if #available(macOS 14.0, *) {
            SettingsGearButton()
        } else {
            Button(action: DemoSettingsOpener.openLegacy) {
                DemoSettingsOpener.label
            }
            .help("Feature flags and style (⌘,)")
        }
    }

    /// Label beside a menu picker, so the title cannot collapse into a vertical stack.
    private func labeledPopup<Selection: Hashable>(
        _ title: String,
        selection: Binding<Selection>,
        help: String,
        @ViewBuilder content: () -> some View
    ) -> some View {
        HStack(spacing: 4) {
            Text("\(title):")
                .fixedSize()
            Picker(title, selection: selection, content: content)
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityLabel(title)
        }
        .fixedSize()
        .help(help)
    }

}

/// Opens the SwiftUI Settings scene from the gear button.
@available(macOS 14.0, *)
private struct SettingsGearButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button {
            openSettings()
            DemoSettingsOpener.reveal()
        } label: {
            DemoSettingsOpener.label
        }
        .help("Feature flags and style (⌘,)")
    }
}

@MainActor
enum DemoSettingsOpener {
    static var label: some View {
        Label("Settings", systemImage: "gearshape")
            .labelStyle(.iconOnly)
    }

    /// macOS 13 path: invoke the Settings menu item SwiftUI installed.
    static func openLegacy() {
        if !performSettingsMenuItem() {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
        reveal()
    }

    static func reveal() {
        NSApp.activate(ignoringOtherApps: true)
        bringOnScreen()
        DispatchQueue.main.async {
            bringOnScreen()
        }
    }

    private static func bringOnScreen() {
        guard let window = settingsWindow() else { return }
        if let screen = window.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            if !visible.intersects(window.frame) {
                window.setFrameOrigin(NSPoint(
                    x: visible.midX - window.frame.width / 2,
                    y: visible.midY - window.frame.height / 2
                ))
            }
        }
        window.makeKeyAndOrderFront(nil)
    }

    private static func performSettingsMenuItem() -> Bool {
        guard let mainMenu = NSApp.mainMenu else { return false }
        for top in mainMenu.items {
            guard let submenu = top.submenu else { continue }
            for item in submenu.items where isSettingsItem(item) {
                guard let action = item.action else { continue }
                return NSApp.sendAction(action, to: item.target, from: item)
            }
        }
        return false
    }

    private static func isSettingsItem(_ item: NSMenuItem) -> Bool {
        let flags = item.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask)
        let commandOnly = flags.contains(.command)
            && !flags.contains(.shift)
            && !flags.contains(.option)
            && !flags.contains(.control)
        if item.keyEquivalent == ",", commandOnly { return true }
        let title = item.title.lowercased()
        return title == "settings…" || title == "settings..." || title == "preferences…"
    }

    static func isSettingsWindow(_ window: NSWindow) -> Bool {
        let title = window.title.lowercased()
        return title == "settings" || title.hasSuffix(" settings") || title == "preferences"
    }

    private static func settingsWindow() -> NSWindow? {
        NSApp.windows.first(where: isSettingsWindow)
    }
}
