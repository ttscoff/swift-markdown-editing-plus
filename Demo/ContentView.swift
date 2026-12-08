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
                Button(action: Self.openSettingsWindow) {
                    Label("Settings", systemImage: "gearshape")
                        .labelStyle(.iconOnly)
                }
                .help("Feature flags and style (⌘,)")
                Text(document.isDirty ? "Unsaved" : "Saved")
                    .font(.caption)
                    .foregroundStyle(document.isDirty ? .orange : .secondary)
                    .fixedSize()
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
