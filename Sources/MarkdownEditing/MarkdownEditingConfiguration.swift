import Foundation

/// Resolves feature flags and style through closures, UserDefaults, then code defaults.
public final class MarkdownEditingConfiguration: @unchecked Sendable {
    public typealias FeatureProvider = @Sendable () -> Bool

    private struct FeatureBinding {
        var provider: FeatureProvider?
        var defaultsKey: String?
        var defaultsSuite: UserDefaults
        var boundDefault: Bool?
        var codeDefault: Bool?
    }

    private var features: [MarkdownEditingFeature: FeatureBinding] = [:]
    private var styleProviders: [PartialKeyPath<MarkdownEditingStyle>: () -> Any] = [:]
    private let lock = NSLock()

    public var style: MarkdownEditingStyle
    public var defaults: UserDefaults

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

    // MARK: - Snapshot for engine calls

    public func resolvedStyle() -> MarkdownEditingStyle {
        style
    }
}
