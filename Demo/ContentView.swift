import AppKit
import MarkdownEditing
import SwiftUI

struct ContentView: View {
    @ObservedObject var document: DemoDocument
    @ObservedObject private var preferences = DemoPreferences.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(document.windowTitle)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Picker("Focus", selection: focusBinding) {
                    ForEach(MarkdownFocusMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
                .help("Dim everything except the current sentence or paragraph")
                Picker("Typewriter", selection: typewriterBinding) {
                    ForEach(MarkdownTypewriterMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
                .help("Keep the caret line at the top (20%), middle, or bottom (20%) of the view")
                Button("Ref Link") {
                    document.magicReference()
                }
                .help("Magic reference link (F6 / ⌃⌘R)")
                Button("Footnote") {
                    document.magicFootnote()
                }
                .help("Magic footnote (F7 / ⌃⌘F)")
                Button("Settings…") {
                    Self.openSettingsWindow()
                }
                .help("Feature flags and style (⌘,)")
                Text(document.isDirty ? "Unsaved" : "Saved")
                    .font(.caption)
                    .foregroundStyle(document.isDirty ? .orange : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)

            MarkdownEditorView(document: document)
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

    private static func openSettingsWindow() {
        // macOS 14+ uses showSettingsWindow:; 13 still has showPreferencesWindow:.
        let newer = Selector(("showSettingsWindow:"))
        let older = Selector(("showPreferencesWindow:"))
        if NSApp.responds(to: newer) {
            NSApp.sendAction(newer, to: nil, from: nil)
        } else {
            NSApp.sendAction(older, to: nil, from: nil)
        }
    }
}
