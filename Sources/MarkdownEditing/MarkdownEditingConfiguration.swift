import Foundation

/// Resolves feature flags and style through closures, UserDefaults, then code defaults.
public final class MarkdownEditingConfiguration: @unchecked Sendable {
    public typealias FeatureProvider = @Sendable () -> Bool
    public typealias ShortcutProvider = @Sendable () -> [MarkdownKeyChord]
    public typealias UnorderedBulletProvider = @Sendable () -> MarkdownEditingStyle.UnorderedBullet
    public typealias EmphasisMarkerProvider = @Sendable () -> MarkdownEditingStyle.EmphasisMarker
    public typealias CaretStyleProvider = @Sendable () -> CaretStyle

    private struct FeatureBinding {
        var provider: FeatureProvider?
        var defaultsKey: String?
        var defaultsSuite: UserDefaults
        var boundDefault: Bool?
        var codeDefault: Bool?
    }

    private struct ShortcutBinding {
        var provider: ShortcutProvider?
        var defaultsKey: String?
        var defaultsSuite: UserDefaults
        var codeValue: [MarkdownKeyChord]?
    }

    private var features: [MarkdownEditingFeature: FeatureBinding] = [:]
    private var commandShortcuts: [MarkdownEditingCommand: ShortcutBinding] = [:]
    private let lock = NSLock()

    /// Base style values. Prefer `bindUnorderedBullet` / `setUnorderedBullet` when the
    /// host or end user should change the list marker without rebuilding this struct.
    public var style: MarkdownEditingStyle
    public var defaults: UserDefaults

    private var unorderedBulletProvider: UnorderedBulletProvider?
    private var unorderedBulletKey: String?
    private var unorderedBulletSuite: UserDefaults?
    private var unorderedBulletBoundDefault: MarkdownEditingStyle.UnorderedBullet?

    private var boldMarkerProvider: EmphasisMarkerProvider?
    private var boldMarkerKey: String?
    private var boldMarkerSuite: UserDefaults?
    private var boldMarkerBoundDefault: MarkdownEditingStyle.EmphasisMarker?

    private var italicMarkerProvider: EmphasisMarkerProvider?
    private var italicMarkerKey: String?
    private var italicMarkerSuite: UserDefaults?
    private var italicMarkerBoundDefault: MarkdownEditingStyle.EmphasisMarker?

    private var fixedCaretStyle = CaretStyle()
    private var caretStyleProvider: CaretStyleProvider?
    private var caretDisplayHandler: (@Sendable () -> Void)?

    public init(
        style: MarkdownEditingStyle = .init(),
        defaults: UserDefaults = .standard
    ) {
        self.style = style
        self.defaults = defaults
    }

    // MARK: - Feature resolution

    public func isEnabled(_ feature: MarkdownEditingFeature) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let binding = features[feature]
        if let provider = binding?.provider {
            return provider()
        }
        if let key = binding?.defaultsKey {
            let store = binding?.defaultsSuite ?? defaults
            if store.object(forKey: key) != nil {
                return store.bool(forKey: key)
            }
            if let boundDefault = binding?.boundDefault {
                return boundDefault
            }
        }
        if let codeDefault = binding?.codeDefault {
            return codeDefault
        }
        return feature.defaultEnabled
    }

    public func set(_ feature: MarkdownEditingFeature, enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        var binding = features[feature] ?? FeatureBinding(defaultsSuite: defaults)
        binding.codeDefault = enabled
        binding.provider = nil
        binding.defaultsKey = nil
        features[feature] = binding
    }

    public func bind(
        _ feature: MarkdownEditingFeature,
        key: String,
        default defaultValue: Bool? = nil,
        defaults suite: UserDefaults? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        var binding = features[feature] ?? FeatureBinding(defaultsSuite: suite ?? defaults)
        binding.defaultsKey = key
        binding.boundDefault = defaultValue
        binding.defaultsSuite = suite ?? defaults
        binding.provider = nil
        features[feature] = binding
        let store = binding.defaultsSuite
        if store.object(forKey: key) == nil, let defaultValue {
            store.register(defaults: [key: defaultValue])
        }
    }

    public func bind(_ feature: MarkdownEditingFeature, provider: @escaping FeatureProvider) {
        lock.lock()
        defer { lock.unlock() }
        var binding = features[feature] ?? FeatureBinding(defaultsSuite: defaults)
        binding.provider = provider
        binding.defaultsKey = nil
        features[feature] = binding
    }

    public func enableAllTypingDefaults() {
        for feature in MarkdownEditingFeature.allCases where feature.defaultEnabled {
            set(feature, enabled: true)
        }
    }

    /// Turns on every feature, including ones that default off (presentation, wiki, wraps).
    public func enableAllFeatures() {
        for feature in MarkdownEditingFeature.allCases {
            set(feature, enabled: true)
        }
    }

    // MARK: - Shortcut resolution

    /// Chords for `command`: provider, then a present defaults string, then a code value, then the command default.
    ///
    /// An empty defaults string or an empty provider clears the command. A string `decode` rejects falls through.
    /// A missing defaults key falls through. This method does not register a default string.
    public func shortcuts(for command: MarkdownEditingCommand) -> [MarkdownKeyChord] {
        lock.lock()
        defer { lock.unlock() }
        let binding = commandShortcuts[command]
        if let provider = binding?.provider {
            return provider()
        }
        if let key = binding?.defaultsKey {
            let store = binding?.defaultsSuite ?? defaults
            if store.object(forKey: key) != nil,
               let raw = store.string(forKey: key),
               let chords = MarkdownKeyChord.decode(raw) {
                return chords
            }
        }
        if let codeValue = binding?.codeValue {
            return codeValue
        }
        return command.defaultShortcuts
    }

    /// Stores `shortcuts` as the code value and clears the provider and defaults key.
    ///
    /// Returns false, and changes nothing, when any chord fails `isLegal`. An empty array is legal.
    @discardableResult
    public func set(_ command: MarkdownEditingCommand, shortcuts: [MarkdownKeyChord]) -> Bool {
        guard shortcuts.allSatisfy(MarkdownKeyChord.isLegal) else { return false }
        lock.lock()
        defer { lock.unlock() }
        var binding = commandShortcuts[command] ?? ShortcutBinding(defaultsSuite: defaults)
        binding.codeValue = shortcuts
        binding.provider = nil
        binding.defaultsKey = nil
        commandShortcuts[command] = binding
        return true
    }

    /// Reads `key` from `suite` on each lookup. Clears the provider and the code value.
    ///
    /// Does not register the command's default string. A missing key keeps falling through.
    public func bind(
        _ command: MarkdownEditingCommand,
        key: String,
        defaults suite: UserDefaults? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        var binding = commandShortcuts[command] ?? ShortcutBinding(defaultsSuite: suite ?? defaults)
        binding.defaultsKey = key
        binding.defaultsSuite = suite ?? defaults
        binding.provider = nil
        binding.codeValue = nil
        commandShortcuts[command] = binding
    }

    /// Uses `provider` on each lookup and clears the defaults key.
    public func bind(
        _ command: MarkdownEditingCommand,
        provider: @escaping ShortcutProvider
    ) {
        lock.lock()
        defer { lock.unlock() }
        var binding = commandShortcuts[command] ?? ShortcutBinding(defaultsSuite: defaults)
        binding.provider = provider
        binding.defaultsKey = nil
        commandShortcuts[command] = binding
    }

    // MARK: - Style: unordered bullet

    public func setUnorderedBullet(_ bullet: MarkdownEditingStyle.UnorderedBullet) {
        lock.lock()
        defer { lock.unlock() }
        style.unorderedBullet = bullet
        unorderedBulletProvider = nil
        unorderedBulletKey = nil
    }

    public func bindUnorderedBullet(
        key: String,
        default defaultValue: MarkdownEditingStyle.UnorderedBullet? = nil,
        defaults suite: UserDefaults? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        unorderedBulletKey = key
        unorderedBulletBoundDefault = defaultValue
        unorderedBulletSuite = suite ?? defaults
        unorderedBulletProvider = nil
        let store = unorderedBulletSuite ?? defaults
        if store.object(forKey: key) == nil, let defaultValue {
            store.register(defaults: [key: defaultValue.rawValue])
        }
    }

    public func bindUnorderedBullet(provider: @escaping UnorderedBulletProvider) {
        lock.lock()
        defer { lock.unlock() }
        unorderedBulletProvider = provider
        unorderedBulletKey = nil
    }

    // MARK: - Style: emphasis markers

    public func setBoldMarker(_ marker: MarkdownEditingStyle.EmphasisMarker) {
        lock.lock()
        defer { lock.unlock() }
        style.boldMarker = marker
        boldMarkerProvider = nil
        boldMarkerKey = nil
    }

    public func bindBoldMarker(
        key: String,
        default defaultValue: MarkdownEditingStyle.EmphasisMarker? = nil,
        defaults suite: UserDefaults? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        boldMarkerKey = key
        boldMarkerBoundDefault = defaultValue
        boldMarkerSuite = suite ?? defaults
        boldMarkerProvider = nil
        let store = boldMarkerSuite ?? defaults
        if store.object(forKey: key) == nil, let defaultValue {
            store.register(defaults: [key: defaultValue.rawValue])
        }
    }

    public func bindBoldMarker(provider: @escaping EmphasisMarkerProvider) {
        lock.lock()
        defer { lock.unlock() }
        boldMarkerProvider = provider
        boldMarkerKey = nil
    }

    public func setItalicMarker(_ marker: MarkdownEditingStyle.EmphasisMarker) {
        lock.lock()
        defer { lock.unlock() }
        style.italicMarker = marker
        italicMarkerProvider = nil
        italicMarkerKey = nil
    }

    public func bindItalicMarker(
        key: String,
        default defaultValue: MarkdownEditingStyle.EmphasisMarker? = nil,
        defaults suite: UserDefaults? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        italicMarkerKey = key
        italicMarkerBoundDefault = defaultValue
        italicMarkerSuite = suite ?? defaults
        italicMarkerProvider = nil
        let store = italicMarkerSuite ?? defaults
        if store.object(forKey: key) == nil, let defaultValue {
            store.register(defaults: [key: defaultValue.rawValue])
        }
    }

    public func bindItalicMarker(provider: @escaping EmphasisMarkerProvider) {
        lock.lock()
        defer { lock.unlock() }
        italicMarkerProvider = provider
        italicMarkerKey = nil
    }

    // MARK: - Style: caret

    public func setCaretStyle(_ style: CaretStyle) {
        lock.lock()
        fixedCaretStyle = style
        caretStyleProvider = nil
        let redraw = caretDisplayHandler
        lock.unlock()
        redraw?()
    }

    public func bindCaretStyle(provider: @escaping CaretStyleProvider) {
        lock.lock()
        caretStyleProvider = provider
        fixedCaretStyle = CaretStyle()
        let redraw = caretDisplayHandler
        lock.unlock()
        redraw?()
    }

    public func resolvedCaretStyle() -> CaretStyle {
        lock.lock()
        defer { lock.unlock() }
        if let caretStyleProvider {
            return caretStyleProvider()
        }
        return fixedCaretStyle
    }

    func setCaretDisplayHandler(_ handler: (@Sendable () -> Void)?) {
        lock.lock()
        caretDisplayHandler = handler
        lock.unlock()
    }

    // MARK: - Snapshot for engine calls

    public func resolvedStyle() -> MarkdownEditingStyle {
        lock.lock()
        defer { lock.unlock() }
        var resolved = style
        resolved.unorderedBullet = resolveUnorderedBulletLocked(base: style.unorderedBullet)
        resolved.boldMarker = resolveBoldMarkerLocked(base: style.boldMarker)
        resolved.italicMarker = resolveItalicMarkerLocked(base: style.italicMarker)
        return resolved
    }

    private func resolveUnorderedBulletLocked(
        base: MarkdownEditingStyle.UnorderedBullet
    ) -> MarkdownEditingStyle.UnorderedBullet {
        if let unorderedBulletProvider {
            return unorderedBulletProvider()
        }
        if let key = unorderedBulletKey {
            let store = unorderedBulletSuite ?? defaults
            if let raw = store.string(forKey: key),
               let bullet = MarkdownEditingStyle.UnorderedBullet(rawValue: raw) {
                return bullet
            }
            if let unorderedBulletBoundDefault {
                return unorderedBulletBoundDefault
            }
        }
        return base
    }

    private func resolveBoldMarkerLocked(
        base: MarkdownEditingStyle.EmphasisMarker
    ) -> MarkdownEditingStyle.EmphasisMarker {
        if let boldMarkerProvider {
            return boldMarkerProvider()
        }
        if let key = boldMarkerKey {
            let store = boldMarkerSuite ?? defaults
            if let raw = store.string(forKey: key),
               let marker = MarkdownEditingStyle.EmphasisMarker(rawValue: raw) {
                return marker
            }
            if let boldMarkerBoundDefault {
                return boldMarkerBoundDefault
            }
        }
        return base
    }

    private func resolveItalicMarkerLocked(
        base: MarkdownEditingStyle.EmphasisMarker
    ) -> MarkdownEditingStyle.EmphasisMarker {
        if let italicMarkerProvider {
            return italicMarkerProvider()
        }
        if let key = italicMarkerKey {
            let store = italicMarkerSuite ?? defaults
            if let raw = store.string(forKey: key),
               let marker = MarkdownEditingStyle.EmphasisMarker(rawValue: raw) {
                return marker
            }
            if let italicMarkerBoundDefault {
                return italicMarkerBoundDefault
            }
        }
        return base
    }
}
