import AppKit
import Combine
import Foundation
import MarkdownEditing
import UniformTypeIdentifiers

@MainActor
final class DemoDocument: ObservableObject {
    @Published var text: String
    @Published var fileURL: URL?
    @Published var isDirty: Bool = false

    /// Active editor for menu / F-key actions (set by `MarkdownEditorView`).
    static weak var activeEditor: MarkdownTextView?

    private static let markdownType = UTType(filenameExtension: "md") ?? .plainText

    init() {
        self.text = Self.makeStarter()
    }

    func magicReference() {
        DemoEditorActions.magicReference()
    }

    func magicFootnote() {
        DemoEditorActions.magicFootnote()
    }

    private static func makeStarter() -> String {
        #"""
        # MarkdownEditing Demo

        All editing features are enabled except table editing, which starts off. Try:

        - Character pairing: type `(` or `[` or `*`
        - Lists: type `- item` then Return
        - Code fences: type a fence opener then Return. Select several lines, or one whole line, and type ` to wrap them in a fence. The caret lands on the opening fence so a language can be typed; Return then jumps past the closer. Select text and type $ for inline math, or a whole line for a $$ block
        - ⌘↩ is Return at the end of the line (a list continues with that line’s marker);
          ⇧⌘↩ inserts a blank line above the current paragraph.
          Inside the table below, those chords insert a row once table editing is on.
        - Settings (⌘,) toggles features, markers, editor themes (Paper / Mono / Modern), and syntax themes (System / Paper / Ink / Signal)
        - Focus mode (toolbar or Focus menu / ⇧⌘0–2): dim all but the current sentence or paragraph
        - Typewriter (toolbar or Typewriter menu): lock the caret line to top / middle / bottom
        - **Bold** with ⌘B, _italic_ with ⌘I, HTML comments with ⌘/
        - Links with ⌘K, images with ⇧⌘K; put the caret in a word and press F6 (or ⌃⌘R) for a reference link —
          the caret jumps to a new `[n]: ` definition at the bottom so you can paste the URL.
          F7 / ⌃⌘F inserts a footnote. Also under the Markdown menu.
        - Tasks: select lines and press ⌥⌘T to make them tasks, or to remove the boxes when every line is already a task. ⌘D checks them. Click a box to toggle it
        - Wiki links: type `[[` then complete a sample title
        - Reference links: type `][` after a label to complete an id from the definitions below
        - CriticMarkup: Edit → CriticMarkup. Accept and Reject cover the selection. Accept All and Reject All cover the document

        - [ ] Click this checkbox
        - [x] Already checked

        Try completing here: [docs][

        ```swift
        print("fence pairing")
        ```

        > Blockquotes continue on Return. ⇧⌘> / ⇧⌘< add or remove a quote level

        1. Ordered lists renumber
        2. After edits

        Paste a URL over selected text to make a Markdown link.

        Table editing has to be turned on in Settings (⌘,) before Tab, Return, and the chords in this table do anything here.

        | Shortcut | Effect | Tried |
        | --- | --- | :---: |
        | Tab | Next cell. The last cell adds a column | [ ] |
        | Shift-Tab | Previous cell | [ ] |
        | Return | First cell of the next row. The last row adds a row | [ ] |
        | ⌘↩ | Insert a blank row below | [ ] |
        | ⇧⌘↩ | Insert a blank row above | [x] |
        | ⌃⌘→ | Move this column right | [ ] |
        | ⌃⌘← | Move this column left | [ ] |
        | ⌃⌘↓ | Move this row down | [ ] |
        | ⌃⌘↑ | Move this row up | [ ] |

        [docs]: https://example.com/docs
        [api]: https://example.com/api
        """#
    }

    var windowTitle: String {
        let name = fileURL?.lastPathComponent ?? "Untitled.md"
        return isDirty ? "\(name) — Edited" : name
    }

    func newDocument() {
        guard confirmDiscardIfNeeded() else { return }
        text = ""
        fileURL = nil
        isDirty = false
    }

    func open() {
        guard confirmDiscardIfNeeded() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text, Self.markdownType]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Open Markdown"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            text = try String(contentsOf: url, encoding: .utf8)
            fileURL = url
            isDirty = false
        } catch {
            presentError(error, title: "Couldn't Open File")
        }
    }

    func save() {
        if let fileURL {
            write(to: fileURL)
        } else {
            saveAs()
        }
    }

    func saveAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.markdownType, .plainText]
        panel.canCreateDirectories = true
        panel.title = "Save Markdown"
        panel.nameFieldStringValue = fileURL?.lastPathComponent ?? "Untitled.md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        write(to: url)
    }

    func updateText(_ newText: String) {
        if text != newText {
            text = newText
            isDirty = true
        }
    }

    private func write(to url: URL) {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            fileURL = url
            isDirty = false
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch {
            presentError(error, title: "Couldn't Save File")
        }
    }

    private func confirmDiscardIfNeeded() -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes you made?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            save()
            return !isDirty
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func presentError(_ error: Error, title: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
