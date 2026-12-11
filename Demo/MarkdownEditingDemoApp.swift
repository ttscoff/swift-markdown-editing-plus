import AppKit
import MarkdownEditing
import SwiftUI

@main
struct MarkdownEditingDemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var document = DemoDocument()

    var body: some Scene {
        WindowGroup {
            ContentView(document: document)
                .frame(minWidth: 720, minHeight: 480)
                .frame(idealWidth: 900, idealHeight: 640)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New") {
                    document.newDocument()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Open…") {
                    document.open()
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    document.save()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Save As…") {
                    document.saveAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandGroup(after: .pasteboard) {
                Menu("CriticMarkup") {
                    Button("Addition") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownCriticAddition(_:)))
                    }
                    Button("Deletion") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownCriticDeletion(_:)))
                    }
                    Button("Highlight") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownCriticHighlight(_:)))
                    }
                    Button("Comment") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownCriticComment(_:)))
                    }
                    Button("Substitution") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownCriticSubstitution(_:)))
                    }
                    Divider()
                    Button("Accept") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownAcceptCritic(_:)))
                    }
                    Button("Reject") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownRejectCritic(_:)))
                    }
                    Divider()
                    Button("Accept All") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownAcceptAllCritic(_:)))
                    }
                    Button("Reject All") {
                        DemoEditorActions.criticMarkup(#selector(MarkdownTextView.markdownRejectAllCritic(_:)))
                    }
                }
            }

            MagicLinkCommands()
            FocusModeCommands()
            TypewriterModeCommands()
        }

        Settings {
            DemoSettingsView()
        }
    }
}

private struct MagicLinkCommands: Commands {
    @FocusedObject private var document: DemoDocument?
    @ObservedObject private var preferences = DemoPreferences.shared

    var body: some Commands {
        CommandMenu("Markdown") {
            Button("Magic Reference Link") {
                if let document {
                    document.magicReference()
                } else {
                    DemoEditorActions.magicReference()
                }
            }
            .markdownMenuShortcut(preferences.shortcuts(for: .magicReference))

            Button("Magic Footnote") {
                if let document {
                    document.magicFootnote()
                } else {
                    DemoEditorActions.magicFootnote()
                }
            }
            .markdownMenuShortcut(preferences.shortcuts(for: .magicFootnote))

            Button("HTML Comment") {
                DemoEditorActions.insertHTMLComment()
            }
            .markdownMenuShortcut(preferences.shortcuts(for: .htmlComment))

            Button("Split into Lines") {
                DemoEditorActions.splitIntoLines()
            }
            .markdownMenuShortcut(preferences.shortcuts(for: .splitIntoLines))
        }
    }
}

/// First character chord in `chords`, skipping F6, F7, Return, and arrows.
private struct MenuCharacterShortcut {
    let key: KeyEquivalent
    let modifiers: EventModifiers

    init?(chords: [MarkdownKeyChord]) {
        guard let chord = chords.first(where: { chord in
            if case .character = chord.key { return true }
            return false
        }), case .character(let character) = chord.key else {
            return nil
        }
        key = KeyEquivalent(character)
        var modifiers = EventModifiers()
        if chord.modifiers.contains(.command) { modifiers.insert(.command) }
        if chord.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if chord.modifiers.contains(.option) { modifiers.insert(.option) }
        if chord.modifiers.contains(.control) { modifiers.insert(.control) }
        self.modifiers = modifiers
    }
}

private extension View {
    @ViewBuilder
    func markdownMenuShortcut(_ chords: [MarkdownKeyChord]) -> some View {
        if let shortcut = MenuCharacterShortcut(chords: chords) {
            keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers)
        } else {
            self
        }
    }
}

private struct FocusModeCommands: Commands {
    @ObservedObject private var preferences = DemoPreferences.shared

    var body: some Commands {
        CommandMenu("Focus") {
            ForEach(MarkdownFocusMode.allCases) { mode in
                Button(mode.label) {
                    preferences.focusMode = mode
                }
                .keyboardShortcut(focusShortcut(mode), modifiers: [.command, .shift])
            }
        }
    }

    private func focusShortcut(_ mode: MarkdownFocusMode) -> KeyEquivalent {
        switch mode {
        case .off: return "0"
        case .sentence: return "1"
        case .paragraph: return "2"
        }
    }
}

private struct TypewriterModeCommands: Commands {
    @ObservedObject private var preferences = DemoPreferences.shared

    var body: some Commands {
        CommandMenu("Typewriter") {
            ForEach(MarkdownTypewriterMode.allCases) { mode in
                Button(mode.label) {
                    preferences.typewriterMode = mode
                }
            }
        }
    }
}
