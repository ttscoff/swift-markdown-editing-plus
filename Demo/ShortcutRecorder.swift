// A host copies this view.
// It is not part of the library target.

import AppKit
import MarkdownEditing
import SwiftUI

/// One settings row: the command name, a click-to-capture field, and Clear.
struct ShortcutRecorder: View {
    let command: MarkdownEditingCommand

    @ObservedObject private var preferences = DemoPreferences.shared
    @State private var capturing = false

    var body: some View {
        HStack {
            Text(command.displayName)
            Spacer(minLength: 12)
            ShortcutCaptureField(
                label: capturing ? "Type a shortcut" : chordLabel,
                isCapturing: capturing,
                onFocus: { capturing = true },
                onLeave: { capturing = false },
                onRecord: { chord in
                    preferences.setShortcut(for: command, chords: [chord])
                }
            )
            .frame(width: 180, height: 22)
            Button("Clear") {
                preferences.setShortcut(for: command, chords: [])
                capturing = false
            }
        }
    }

    private var chordLabel: String {
        let chords = preferences.shortcuts(for: command)
        if chords.isEmpty { return "None" }
        return chords.map(\.displayString).joined(separator: ", ")
    }
}

/// Names from the command table. Raw values stay the storage keys.
extension MarkdownEditingCommand {
    var displayName: String {
        switch self {
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .link: return "Link"
        case .image: return "Image"
        case .htmlComment: return "HTML comment"
        case .indent: return "Indent"
        case .outdent: return "Outdent"
        case .indentByArrow: return "Indent by arrow"
        case .outdentByArrow: return "Outdent by arrow"
        case .commandReturn: return "Command-Return"
        case .blankLineAbove: return "Blank line above"
        case .cycleListMarker: return "Cycle list marker"
        case .splitIntoLines: return "Split into lines"
        case .increaseHeading: return "Increase heading"
        case .decreaseHeading: return "Decrease heading"
        case .increaseBlockquote: return "Increase blockquote"
        case .decreaseBlockquote: return "Decrease blockquote"
        case .toggleTask: return "Toggle task"
        case .markTaskDone: return "Mark tasks done"
        case .moveBlockUp: return "Move block up"
        case .moveBlockDown: return "Move block down"
        case .nextSentence: return "Next sentence"
        case .previousSentence: return "Previous sentence"
        case .expandSelection: return "Expand selection"
        case .shrinkSelection: return "Shrink selection"
        case .magicReference: return "Magic reference"
        case .magicFootnote: return "Magic footnote"
        }
    }
}

private struct ShortcutCaptureField: NSViewRepresentable {
    var label: String
    var isCapturing: Bool
    var onFocus: () -> Void
    var onLeave: () -> Void
    var onRecord: (MarkdownKeyChord) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> ShortcutCaptureNSView {
        let view = ShortcutCaptureNSView()
        view.coordinator = context.coordinator
        view.label = label
        view.capturing = isCapturing
        return view
    }

    func updateNSView(_ view: ShortcutCaptureNSView, context: Context) {
        context.coordinator.parent = self
        view.label = label
        guard view.capturing != isCapturing else { return }
        view.capturing = isCapturing
        if !isCapturing, view.window?.firstResponder === view {
            view.window?.makeFirstResponder(nil)
        }
    }

    final class Coordinator {
        var parent: ShortcutCaptureField

        init(_ parent: ShortcutCaptureField) {
            self.parent = parent
        }

        func handle(_ event: NSEvent, in view: ShortcutCaptureNSView) {
            guard view.capturing else { return }
            if event.isARepeat { return }
            if Self.isEscape(event) {
                view.endCapture()
                parent.onLeave()
                return
            }
            guard let key = Self.markdownKey(from: event) else {
                NSSound.beep()
                return
            }
            let chord = MarkdownKeyChord(key: key, modifiers: event.modifierFlags)
            guard MarkdownKeyChord.isLegal(chord) else {
                NSSound.beep()
                return
            }
            parent.onRecord(chord)
            view.endCapture()
            parent.onLeave()
        }

        private static func isEscape(_ event: NSEvent) -> Bool {
            if event.keyCode == 53 { return true }
            return event.charactersIgnoringModifiers == "\u{1b}"
        }

        /// Maps a key down onto `MarkdownKey`. `MarkdownKeyChord.init` drops `.function`.
        private static func markdownKey(from event: NSEvent) -> MarkdownKey? {
            switch event.specialKey {
            case .f6: return .f6
            case .f7: return .f7
            case .leftArrow: return .left
            case .rightArrow: return .right
            case .upArrow: return .up
            case .downArrow: return .down
            case .carriageReturn, .enter: return .return
            default: break
            }
            switch event.keyCode {
            case 97: return .f6
            case 98: return .f7
            case 123: return .left
            case 124: return .right
            case 125: return .down
            case 126: return .up
            case 36, 76: return .return
            default: break
            }
            let ignoring = event.charactersIgnoringModifiers ?? ""
            guard ignoring.count == 1, let character = ignoring.first else { return nil }
            if let scalar = character.unicodeScalars.first,
               scalar.value >= 0xF700 && scalar.value <= 0xF8FF {
                return nil
            }
            // Inverse of MarkdownKeyChord.matchesCharacter on a US keyboard.
            let shift = event.modifierFlags.contains(.shift)
            let mapped: Character
            switch character {
            case "." where shift:
                mapped = ">"
            case "," where shift:
                mapped = "<"
            case "+":
                mapped = "="
            default:
                let lowered = String(character).lowercased()
                guard lowered.count == 1, let stored = lowered.first else { return nil }
                mapped = stored
            }
            return .character(mapped)
        }
    }
}

private final class ShortcutCaptureNSView: NSView {
    var label = "" {
        didSet { refreshAppearance() }
    }

    var capturing = false {
        didSet { if capturing != oldValue { refreshAppearance() } }
    }

    private var shownText: String {
        capturing ? "Type a shortcut" : label
    }

    private func refreshAppearance() {
        let shown = shownText
        if toolTip != shown { toolTip = shown }
        needsDisplay = true
    }

    var coordinator: ShortcutCaptureField.Coordinator?

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            capturing = true
            coordinator?.parent.onFocus()
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted, capturing {
            capturing = false
            coordinator?.parent.onLeave()
        }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        guard capturing, let coordinator else {
            super.keyDown(with: event)
            return
        }
        coordinator.handle(event, in: self)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard capturing, event.type == .keyDown else { return false }
        coordinator?.handle(event, in: self)
        return true
    }

    func endCapture() {
        capturing = false
        if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let lineWidth: CGFloat = capturing ? 2 : 1
        let rect = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        if capturing {
            NSColor.controlAccentColor.setStroke()
        } else {
            NSColor.separatorColor.setStroke()
        }
        path.lineWidth = lineWidth
        path.stroke()

        let shown = shownText
        let placeholder = shown == "None" || shown == "Type a shortcut"
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: placeholder ? NSColor.secondaryLabelColor : NSColor.labelColor,
            .paragraphStyle: paragraph
        ]
        let text = shown as NSString
        let size = text.size(withAttributes: attributes)
        let textRect = NSRect(
            x: bounds.minX + 6,
            y: (bounds.height - size.height) / 2,
            width: max(0, bounds.width - 12),
            height: size.height
        )
        text.draw(in: textRect, withAttributes: attributes)
    }
}
