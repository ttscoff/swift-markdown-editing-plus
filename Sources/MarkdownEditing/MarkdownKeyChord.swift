import AppKit

/// A key that can be bound as a Markdown editing shortcut.
public enum MarkdownKey: Equatable, Sendable {
    case character(Character)
    case `return`
    case left
    case right
    case up
    case down
    case f6
    case f7
}

/// A key held together with modifier flags.
///
/// Storage order is `control`, `option`, `shift`, `command`, then the key.
/// Display order is `⌃⌥⇧⌘`, then the key.
public struct MarkdownKeyChord: Equatable, Sendable {
    public let key: MarkdownKey
    public let modifiers: NSEvent.ModifierFlags

    public init(key: MarkdownKey, modifiers: NSEvent.ModifierFlags) {
        self.key = key
        self.modifiers = modifiers.intersection([.command, .option, .control, .shift])
    }

    /// Canonical storage token, such as `control+shift+l` or `f6`.
    public var storageString: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("control") }
        if modifiers.contains(.option) { parts.append("option") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.command) { parts.append("command") }
        parts.append(key.storageToken)
        return parts.joined(separator: "+")
    }

    /// Menu-style label, such as `⌃⇧L` or `F6`.
    public var displayString: String {
        var symbols = ""
        if modifiers.contains(.control) { symbols.append("⌃") }
        if modifiers.contains(.option) { symbols.append("⌥") }
        if modifiers.contains(.shift) { symbols.append("⇧") }
        if modifiers.contains(.command) { symbols.append("⌘") }
        symbols.append(key.displayToken)
        return symbols
    }

    /// True when Command, Option, Control, and Shift match and the key matches.
    /// Function, caps lock, and numeric pad are ignored.
    public func matches(_ event: NSEvent) -> Bool {
        let chordFlags: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        let flags = event.modifierFlags.intersection(chordFlags)
        guard flags == modifiers else { return false }
        return key.matches(event)
    }

    public static func encode(_ chords: [MarkdownKeyChord]) -> String {
        chords.map(\.storageString).joined(separator: ",")
    }

    /// Empty input is an empty list. Any unknown or illegal token rejects the whole string.
    public static func decode(_ string: String) -> [MarkdownKeyChord]? {
        if string.isEmpty { return [] }
        var chords: [MarkdownKeyChord] = []
        let tokens = string.split(separator: ",", omittingEmptySubsequences: false)
        for token in tokens {
            guard let chord = parse(String(token)), isLegal(chord) else { return nil }
            chords.append(chord)
        }
        return chords
    }

    /// True when Command, Option, or Control is held, or the key is F6 or F7.
    public static func isLegal(_ chord: MarkdownKeyChord) -> Bool {
        let flags = chord.modifiers
        if flags.contains(.command) || flags.contains(.option) || flags.contains(.control) {
            return true
        }
        return chord.key == .f6 || chord.key == .f7
    }

    private static func parse(_ token: String) -> MarkdownKeyChord? {
        let parts = token.split(separator: "+", omittingEmptySubsequences: false).map {
            $0.lowercased()
        }
        guard let keyToken = parts.last, !keyToken.isEmpty else { return nil }
        guard parts.dropLast().allSatisfy({ !$0.isEmpty }) else { return nil }
        var flags = NSEvent.ModifierFlags()
        for name in parts.dropLast() {
            switch name {
            case "control": flags.insert(.control)
            case "option": flags.insert(.option)
            case "shift": flags.insert(.shift)
            case "command": flags.insert(.command)
            default: return nil
            }
        }
        guard let key = MarkdownKey(storageToken: keyToken) else { return nil }
        return MarkdownKeyChord(key: key, modifiers: flags)
    }
}

extension MarkdownKey {
    fileprivate var storageToken: String {
        switch self {
        case .character(let character):
            return String(character).lowercased()
        case .return:
            return "return"
        case .left:
            return "left"
        case .right:
            return "right"
        case .up:
            return "up"
        case .down:
            return "down"
        case .f6:
            return "f6"
        case .f7:
            return "f7"
        }
    }

    fileprivate var displayToken: String {
        switch self {
        case .character(let character):
            return String(character).uppercased()
        case .return:
            return "↩"
        case .left:
            return "←"
        case .right:
            return "→"
        case .up:
            return "↑"
        case .down:
            return "↓"
        case .f6:
            return "F6"
        case .f7:
            return "F7"
        }
    }

    fileprivate init?(storageToken: String) {
        switch storageToken {
        case "return": self = .return
        case "left": self = .left
        case "right": self = .right
        case "up": self = .up
        case "down": self = .down
        case "f6": self = .f6
        case "f7": self = .f7
        default:
            guard storageToken.count == 1, let character = storageToken.first else { return nil }
            self = .character(character)
        }
    }

    fileprivate func matches(_ event: NSEvent) -> Bool {
        switch self {
        case .character(let character):
            return matchesCharacter(character, event: event)
        case .return:
            if event.keyCode == 36 || event.keyCode == 76 { return true }
            if event.specialKey == .carriageReturn || event.specialKey == .enter { return true }
            let ignoring = event.charactersIgnoringModifiers ?? ""
            let raw = event.characters ?? ""
            return ignoring == "\r" || ignoring == "\n" || raw == "\r" || raw == "\n"
        case .left:
            return event.keyCode == 123
        case .right:
            return event.keyCode == 124
        case .down:
            return event.keyCode == 125
        case .up:
            return event.keyCode == 126
        case .f6:
            return event.specialKey == .f6 || event.keyCode == 97
        case .f7:
            return event.specialKey == .f7 || event.keyCode == 98
        }
    }

    /// US keyboards report shifted punctuation through a different unmodified character.
    private func matchesCharacter(_ character: Character, event: NSEvent) -> Bool {
        let ignoring = event.charactersIgnoringModifiers ?? ""
        let raw = event.characters ?? ""
        if ignoring.lowercased() == String(character).lowercased() { return true }
        switch character {
        case ">":
            return ignoring == "." || raw == ">"
        case "<":
            return ignoring == "," || raw == "<"
        case "=":
            return ignoring == "+"
        default:
            return false
        }
    }
}
