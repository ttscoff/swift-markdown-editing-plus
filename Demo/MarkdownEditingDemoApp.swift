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
        }
    }
}
