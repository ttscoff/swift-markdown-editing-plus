import AppKit

/// Commands `handleKeyDown` matches, in the order they are tried.
///
/// Raw values match the case names. An override replaces the whole default set.
public enum MarkdownEditingCommand: String, CaseIterable, Sendable {
    case bold
    case italic
    case link
    case image
    case htmlComment
    case indent
    case outdent
    case indentByArrow
    case outdentByArrow
    case commandReturn
    case blankLineAbove
    case cycleListMarker
    case splitIntoLines
    case increaseHeading
    case decreaseHeading
    case increaseBlockquote
    case decreaseBlockquote
    case toggleTask
    case markTaskDone
    case moveBlockUp
    case moveBlockDown
    case nextSentence
    case previousSentence
    case expandSelection
    case shrinkSelection
    case magicReference
    case magicFootnote

    /// Chords used when no provider, defaults string, or code value applies.
    public var defaultShortcuts: [MarkdownKeyChord] {
        switch self {
        case .bold:
            return [MarkdownKeyChord(key: .character("b"), modifiers: .command)]
        case .italic:
            return [MarkdownKeyChord(key: .character("i"), modifiers: .command)]
        case .link:
            return [MarkdownKeyChord(key: .character("k"), modifiers: .command)]
        case .image:
            return [MarkdownKeyChord(key: .character("k"), modifiers: [.shift, .command])]
        case .htmlComment:
            return [MarkdownKeyChord(key: .character("/"), modifiers: .command)]
        case .indent:
            return [MarkdownKeyChord(key: .character("]"), modifiers: .command)]
        case .outdent:
            return [MarkdownKeyChord(key: .character("["), modifiers: .command)]
        case .indentByArrow:
            return [MarkdownKeyChord(key: .right, modifiers: [.control, .command])]
        case .outdentByArrow:
            return [MarkdownKeyChord(key: .left, modifiers: [.control, .command])]
        case .commandReturn:
            return [MarkdownKeyChord(key: .return, modifiers: .command)]
        case .blankLineAbove:
            return [MarkdownKeyChord(key: .return, modifiers: [.shift, .command])]
        case .cycleListMarker:
            return [MarkdownKeyChord(key: .character("l"), modifiers: [.shift, .command])]
        case .splitIntoLines:
            return [MarkdownKeyChord(key: .character("l"), modifiers: [.control, .shift])]
        case .increaseHeading:
            return [
                MarkdownKeyChord(key: .character("="), modifiers: [.option, .command]),
                MarkdownKeyChord(key: .character("="), modifiers: [.option, .shift, .command])
            ]
        case .decreaseHeading:
            return [MarkdownKeyChord(key: .character("-"), modifiers: [.option, .command])]
        case .increaseBlockquote:
            return [MarkdownKeyChord(key: .character(">"), modifiers: [.shift, .command])]
        case .decreaseBlockquote:
            return [MarkdownKeyChord(key: .character("<"), modifiers: [.shift, .command])]
        case .toggleTask:
            return [MarkdownKeyChord(key: .character("t"), modifiers: [.option, .command])]
        case .markTaskDone:
            return [MarkdownKeyChord(key: .character("d"), modifiers: .command)]
        case .moveBlockUp:
            return [MarkdownKeyChord(key: .up, modifiers: [.control, .command])]
        case .moveBlockDown:
            return [MarkdownKeyChord(key: .down, modifiers: [.control, .command])]
        case .nextSentence:
            return [MarkdownKeyChord(key: .right, modifiers: [.option, .command])]
        case .previousSentence:
            return [MarkdownKeyChord(key: .left, modifiers: [.option, .command])]
        case .expandSelection:
            return [MarkdownKeyChord(key: .up, modifiers: [.option, .command])]
        case .shrinkSelection:
            return [MarkdownKeyChord(key: .down, modifiers: [.option, .command])]
        case .magicReference:
            return [
                MarkdownKeyChord(key: .f6, modifiers: []),
                MarkdownKeyChord(key: .character("r"), modifiers: [.control, .command])
            ]
        case .magicFootnote:
            return [
                MarkdownKeyChord(key: .f7, modifiers: []),
                MarkdownKeyChord(key: .character("f"), modifiers: [.control, .command])
            ]
        }
    }
}
