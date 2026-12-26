import Foundation
import MarkdownEditing
import SwiftUI

/// Demo-only preferences: every feature flag plus style markers, backed by `UserDefaults`.
@MainActor
final class DemoPreferences: ObservableObject {
    static let shared = DemoPreferences()

    static let listMarkerKey = "MarkdownListMarker"
    static let boldMarkerKey = "MarkdownBoldMarker"
    static let italicMarkerKey = "MarkdownItalicMarker"
    static let indentModeKey = "MarkdownEditing.Demo.IndentMode"
    static let tabWidthKey = "MarkdownEditing.Demo.TabWidth"
    static let editorThemeKey = "MarkdownEditing.Demo.EditorTheme"
    static let syntaxThemeKey = "MarkdownEditing.Demo.SyntaxTheme"
    static let paperSyntaxMigrationKey = "MarkdownEditing.Demo.PaperSyntaxMigrated"
    static let focusModeKey = "MarkdownEditing.Demo.FocusMode"
    static let typewriterModeKey = "MarkdownEditing.Demo.TypewriterMode"
    static let caretShapeKey = "MarkdownEditing.Demo.CaretShape"
    static let caretMotionKey = "MarkdownEditing.Demo.CaretMotion"
    static let caretColorKey = "MarkdownEditing.Demo.CaretColor"

    private let defaults = UserDefaults.standard

    private init() {
        registerDemoDefaults()
        migratePaperSyntaxIfNeeded()
    }

    // MARK: - Keys

    static func featureKey(_ feature: MarkdownEditingFeature) -> String {
        "MarkdownEditing.Demo.Feature.\(feature.rawValue)"
    }

    // MARK: - Features

    func isEnabled(_ feature: MarkdownEditingFeature) -> Bool {
        if defaults.object(forKey: Self.featureKey(feature)) == nil {
            return true // demo default: all on
        }
        return defaults.bool(forKey: Self.featureKey(feature))
    }

    func setFeature(_ feature: MarkdownEditingFeature, enabled: Bool) {
        defaults.set(enabled, forKey: Self.featureKey(feature))
        objectWillChange.send()
    }

    func binding(for feature: MarkdownEditingFeature) -> Binding<Bool> {
        Binding(
            get: { self.isEnabled(feature) },
            set: { self.setFeature(feature, enabled: $0) }
        )
    }

    // MARK: - Style

    var unorderedBullet: MarkdownEditingStyle.UnorderedBullet {
        get {
            if let raw = defaults.string(forKey: Self.listMarkerKey),
               let value = MarkdownEditingStyle.UnorderedBullet(rawValue: raw) {
                return value
            }
            return .dash
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.listMarkerKey)
            objectWillChange.send()
        }
    }

    var boldMarker: MarkdownEditingStyle.EmphasisMarker {
        get {
            if let raw = defaults.string(forKey: Self.boldMarkerKey),
               let value = MarkdownEditingStyle.EmphasisMarker(rawValue: raw) {
                return value
            }
            return .asterisk
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.boldMarkerKey)
            objectWillChange.send()
        }
    }

    var italicMarker: MarkdownEditingStyle.EmphasisMarker {
        get {
            if let raw = defaults.string(forKey: Self.italicMarkerKey),
               let value = MarkdownEditingStyle.EmphasisMarker(rawValue: raw) {
                return value
            }
            return .underscore
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.italicMarkerKey)
            objectWillChange.send()
        }
    }

    enum IndentPreference: String, CaseIterable, Identifiable {
        case tabs
        case spaces
        case detect

        var id: String { rawValue }

        var label: String {
            switch self {
            case .tabs: return "Tabs"
            case .spaces: return "Spaces"
            case .detect: return "Detect from document"
            }
        }
    }

    var indentPreference: IndentPreference {
        get {
            if let raw = defaults.string(forKey: Self.indentModeKey),
               let value = IndentPreference(rawValue: raw) {
                return value
            }
            return .detect
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.indentModeKey)
            objectWillChange.send()
        }
    }

    var tabWidth: Int {
        get {
            let value = defaults.object(forKey: Self.tabWidthKey) as? Int ?? 4
            return min(8, max(2, value))
        }
        set {
            defaults.set(min(8, max(2, newValue)), forKey: Self.tabWidthKey)
            objectWillChange.send()
        }
    }

    var editorTheme: DemoEditorTheme {
        get {
            if let raw = defaults.string(forKey: Self.editorThemeKey),
               let value = DemoEditorTheme(rawValue: raw) {
                return value
            }
            return .mono
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.editorThemeKey)
            objectWillChange.send()
        }
    }

    var syntaxTheme: DemoSyntaxTheme {
        get {
            if let raw = defaults.string(forKey: Self.syntaxThemeKey),
               let value = DemoSyntaxTheme(rawValue: raw) {
                return value
            }
            return .system
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.syntaxThemeKey)
            objectWillChange.send()
        }
    }

    var focusMode: MarkdownFocusMode {
        get {
            if let raw = defaults.string(forKey: Self.focusModeKey),
               let value = MarkdownFocusMode(rawValue: raw) {
                return value
            }
            return .off
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.focusModeKey)
            objectWillChange.send()
        }
    }

    var typewriterMode: MarkdownTypewriterMode {
        get {
            if let raw = defaults.string(forKey: Self.typewriterModeKey),
               let value = MarkdownTypewriterMode(rawValue: raw) {
                return value
            }
            return .off
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.typewriterModeKey)
            objectWillChange.send()
        }
    }

    // MARK: - Shortcuts

    /// Same rule as `MarkdownEditingConfiguration.shortcuts(for:)`: a missing key
    /// uses the command default, `""` clears, a rejected string falls through.
    func shortcuts(for command: MarkdownEditingCommand) -> [MarkdownKeyChord] {
        let key = Self.shortcutKey(command)
        if defaults.object(forKey: key) != nil,
           let raw = defaults.string(forKey: key),
           let chords = MarkdownKeyChord.decode(raw) {
            return chords
        }
        return command.defaultShortcuts
    }

    /// Writes `encode(chords)`. An empty list encodes as `""`, which clears the command.
    func setShortcut(for command: MarkdownEditingCommand, chords: [MarkdownKeyChord]) {
        defaults.set(MarkdownKeyChord.encode(chords), forKey: Self.shortcutKey(command))
        objectWillChange.send()
    }

    private static func shortcutKey(_ command: MarkdownEditingCommand) -> String {
        "markdownEditing.shortcut.\(command.rawValue)"
    }

    var caretStyle: CaretStyle {
        get {
            let shape = defaults.string(forKey: Self.caretShapeKey)
                .flatMap(CaretStyle.Shape.init(rawValue:)) ?? .system
            let motion = defaults.string(forKey: Self.caretMotionKey)
                .flatMap(CaretStyle.Motion.init(rawValue:)) ?? .blink
            return CaretStyle(shape: shape, color: Self.decodeColor(defaults.string(forKey: Self.caretColorKey)), motion: motion)
        }
        set {
            defaults.set(newValue.shape.rawValue, forKey: Self.caretShapeKey)
            defaults.set(newValue.motion.rawValue, forKey: Self.caretMotionKey)
            if let color = newValue.color {
                defaults.set(Self.encodeColor(color), forKey: Self.caretColorKey)
            } else {
                defaults.removeObject(forKey: Self.caretColorKey)
            }
            objectWillChange.send()
        }
    }

    private static func encodeColor(_ color: CaretColor) -> String {
        "\(color.red) \(color.green) \(color.blue) \(color.alpha)"
    }

    private static func decodeColor(_ raw: String?) -> CaretColor? {
        guard let raw else { return nil }
        let parts = raw.split(separator: " ").compactMap { Double($0) }
        guard parts.count == 4 else { return nil }
        return CaretColor(red: parts[0], green: parts[1], blue: parts[2], alpha: parts[3])
    }

    // MARK: - Bulk

    func enableAllFeatures() {
        for feature in MarkdownEditingFeature.allCases {
            defaults.set(true, forKey: Self.featureKey(feature))
        }
        objectWillChange.send()
    }

    func disableAllFeatures() {
        for feature in MarkdownEditingFeature.allCases {
            defaults.set(false, forKey: Self.featureKey(feature))
        }
        objectWillChange.send()
    }

    /// Package defaults for flags; demo-friendly style (dash lists, `**` / `_`).
    func resetToLibraryDefaults() {
        for feature in MarkdownEditingFeature.allCases {
            defaults.set(feature.defaultEnabled, forKey: Self.featureKey(feature))
        }
        unorderedBullet = .asterisk
        boldMarker = .asterisk
        italicMarker = .underscore
        indentPreference = .detect
        tabWidth = 4
        editorTheme = .mono
        syntaxTheme = .system
        focusMode = .off
        typewriterMode = .off
        for command in MarkdownEditingCommand.allCases {
            defaults.removeObject(forKey: Self.shortcutKey(command))
        }
        caretStyle = CaretStyle()
        // Style setters already send objectWillChange; ensure one more for features.
        objectWillChange.send()
    }

    /// Paper used to sit on the System syntax palette. Move that pair to the Paper palette once.
    private func migratePaperSyntaxIfNeeded() {
        guard !defaults.bool(forKey: Self.paperSyntaxMigrationKey) else { return }
        if editorTheme == .paper {
            let raw = defaults.string(forKey: Self.syntaxThemeKey)
            if raw == nil || raw == DemoSyntaxTheme.system.rawValue {
                defaults.set(DemoSyntaxTheme.paper.rawValue, forKey: Self.syntaxThemeKey)
            }
            if focusMode == .off {
                defaults.set(MarkdownFocusMode.paragraph.rawValue, forKey: Self.focusModeKey)
            }
        }
        defaults.set(true, forKey: Self.paperSyntaxMigrationKey)
    }

    // MARK: - Apply to editor config

    func configure(_ config: MarkdownEditingConfiguration) {
        // Demo registers “all on” so first launch matches the previous always-on demo.
        for feature in MarkdownEditingFeature.allCases {
            config.bind(feature, key: Self.featureKey(feature), default: true)
        }
        for command in MarkdownEditingCommand.allCases {
            config.bind(command, key: "markdownEditing.shortcut.\(command.rawValue)", defaults: defaults)
        }
        config.bindUnorderedBullet(key: Self.listMarkerKey, default: .dash)
        config.bindBoldMarker(key: Self.boldMarkerKey, default: .asterisk)
        config.bindItalicMarker(key: Self.italicMarkerKey, default: .underscore)
        config.bindCaretStyle {
            MainActor.assumeIsolated { DemoPreferences.shared.caretStyle }
        }
        applyStyle(to: config)
    }

    func applyStyle(to config: MarkdownEditingConfiguration) {
        config.style.tabWidth = tabWidth
        switch indentPreference {
        case .tabs:
            config.style.indentMode = .tabs
        case .spaces:
            config.style.indentMode = .spaces(tabWidth)
        case .detect:
            config.style.indentMode = .detectFromDocument
        }
    }

    // MARK: - Defaults registration

    private func registerDemoDefaults() {
        var registered: [String: Any] = [
            Self.listMarkerKey: MarkdownEditingStyle.UnorderedBullet.dash.rawValue,
            Self.boldMarkerKey: MarkdownEditingStyle.EmphasisMarker.asterisk.rawValue,
            Self.italicMarkerKey: MarkdownEditingStyle.EmphasisMarker.underscore.rawValue,
            Self.indentModeKey: IndentPreference.detect.rawValue,
            Self.tabWidthKey: 4,
            Self.editorThemeKey: DemoEditorTheme.mono.rawValue,
            Self.syntaxThemeKey: DemoSyntaxTheme.system.rawValue,
            Self.focusModeKey: MarkdownFocusMode.off.rawValue,
            Self.typewriterModeKey: MarkdownTypewriterMode.off.rawValue,
            Self.caretShapeKey: CaretStyle.Shape.system.rawValue,
            Self.caretMotionKey: CaretStyle.Motion.blink.rawValue,
        ]
        for feature in MarkdownEditingFeature.allCases {
            registered[Self.featureKey(feature)] = feature != .tableEditing
        }
        defaults.register(defaults: registered)
    }
}

extension MarkdownEditingFeature {
    var demoTitle: String {
        let spaced = rawValue.replacingOccurrences(
            of: "([a-z0-9])([A-Z])",
            with: "$1 $2",
            options: .regularExpression
        )
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    static let demoSections: [(title: String, features: [MarkdownEditingFeature])] = [
        ("Typing", [
            .multipleCursors,
            .characterPairing, .htmlTagClosing, .bracePairing, .highlightWrap, .strikethroughWrap, .mathWrap,
            .codeFencePairing, .fenceWrapCaretOnOpener, .listContinuation, .emptyItemCleanup, .numberedListRenumber,
            .blockquoteContinuation, .blockquotePaste, .indentOutdent, .softTabs, .tabIndentsListItems,
            .headerContinuation, .tableRowContinuation, .tableEditing
        ]),
        ("Shortcuts / paste", [
            .smartURLPaste, .smartListPaste, .smartHTMLPaste, .imageDrop, .boldItalic, .listMarkerCycle, .headingLevel,
            .blockquoteLevel,
            .markdownLink, .htmlComment, .magicReferenceLink, .magicFootnote, .moveBlock,
            .sentenceNavigation, .semanticSelection
        ]),
        ("nvALT extras", [
            .taskLists, .markTaskDone, .checkboxClick, .tabMagicLink, .referenceCompletion, .footnoteCompletion,
            .wikiCompletion, .fenceLanguageCompletion, .wikiLinkPairing
        ]),
        ("Commands", [
            .criticMarkup, .cleanupLists, .cleanupParagraphs, .cleanupTables,
            .cleanupSmartTypography
        ]),
        ("Presentation", [
            .syntaxHighlighting, .tableMonospace, .showInvisibles, .highlightGremlins, .lineNumbers,
            .codeSpellingExclusion
        ])
    ]
}
