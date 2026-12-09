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

    var body: some Commands {
        CommandMenu("Markdown") {
            Button("Magic Reference Link") {
                if let document {
                    document.magicReference()
                } else {
                    DemoEditorActions.magicReference()
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .control])

            Button("Magic Footnote") {
                if let document {
                    document.magicFootnote()
                } else {
                    DemoEditorActions.magicFootnote()
                }
            }
            .keyboardShortcut("f", modifiers: [.command, .control])

            Button("HTML Comment") {
                DemoEditorActions.insertHTMLComment()
            }
            .keyboardShortcut("/", modifiers: .command)

            Button("Split into Lines") {
                DemoEditorActions.splitIntoLines()
            }
            .keyboardShortcut("l", modifiers: [.control, .shift])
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
