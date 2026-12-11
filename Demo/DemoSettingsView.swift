import MarkdownEditing
import SwiftUI

struct DemoSettingsView: View {
    @ObservedObject private var prefs = DemoPreferences.shared

    var body: some View {
        Form {
            Section {
                HStack {
                    Button("Enable All") { prefs.enableAllFeatures() }
                    Button("Disable All") { prefs.disableAllFeatures() }
                    Button("Reset to Defaults") { prefs.resetToLibraryDefaults() }
                        .help("Library feature defaults, cleared shortcut overrides, * / ** / _ markers, detect indent")
                }
            }

            Section("Editor theme") {
                Picker("Theme", selection: themeBinding) {
                    ForEach(DemoEditorTheme.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                Text(prefs.editorTheme.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Font, background, and line height. Syntax colors are the picker below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Syntax theme") {
                Picker("Syntax", selection: syntaxThemeBinding) {
                    ForEach(DemoSyntaxTheme.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                Text(prefs.syntaxTheme.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Focus mode") {
                Picker("Focus", selection: focusBinding) {
                    ForEach(MarkdownFocusMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text("Dims everything except the current sentence or paragraph. Also under Focus in the menu bar (⇧⌘0 / 1 / 2).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Typewriter") {
                Picker("Caret line", selection: typewriterBinding) {
                    ForEach(MarkdownTypewriterMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text("Locks the caret line to 20% from the top, dead middle, or 20% from the bottom, with scroll padding so edges can reach those bands.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Style") {
                Picker("List marker", selection: bulletBinding) {
                    ForEach(MarkdownEditingStyle.UnorderedBullet.allCases, id: \.self) { bullet in
                        Text(bullet.rawValue).tag(bullet)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Bold marker", selection: boldBinding) {
                    Text("**").tag(MarkdownEditingStyle.EmphasisMarker.asterisk)
                    Text("__").tag(MarkdownEditingStyle.EmphasisMarker.underscore)
                }
                .pickerStyle(.segmented)

                Picker("Italic marker", selection: italicBinding) {
                    Text("*").tag(MarkdownEditingStyle.EmphasisMarker.asterisk)
                    Text("_").tag(MarkdownEditingStyle.EmphasisMarker.underscore)
                }
                .pickerStyle(.segmented)

                Picker("Indent", selection: indentBinding) {
                    ForEach(DemoPreferences.IndentPreference.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }

                Stepper(value: tabWidthBinding, in: 2...8) {
                    Text(prefs.indentPreference == .tabs
                         ? "Tab width: \(prefs.tabWidth)"
                         : "Spaces per indent: \(prefs.tabWidth)")
                }
            }

            Section("Shortcuts") {
                ForEach(MarkdownEditingCommand.allCases, id: \.self) { command in
                    ShortcutRecorder(command: command)
                }
            }

            Section("Caret") {
                CaretStyleEditor(style: caretBinding)
                Text("System bar, blink, and the insertion point color until a control here changes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(MarkdownEditingFeature.demoSections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.features, id: \.self) { feature in
                        Toggle(feature.demoTitle, isOn: prefs.binding(for: feature))
                    }
                }
            }
        }
        .groupedSettingsForm()
        .padding()
        .frame(minWidth: 420, minHeight: 480)
    }

    private var themeBinding: Binding<DemoEditorTheme> {
        Binding(get: { prefs.editorTheme }, set: { newValue in
            prefs.editorTheme = newValue
            guard newValue == .paper else { return }
            prefs.syntaxTheme = .paper
            if prefs.focusMode == .off {
                prefs.focusMode = .paragraph
            }
        })
    }

    private var syntaxThemeBinding: Binding<DemoSyntaxTheme> {
        Binding(get: { prefs.syntaxTheme }, set: { prefs.syntaxTheme = $0 })
    }

    private var focusBinding: Binding<MarkdownFocusMode> {
        Binding(get: { prefs.focusMode }, set: { prefs.focusMode = $0 })
    }

    private var typewriterBinding: Binding<MarkdownTypewriterMode> {
        Binding(get: { prefs.typewriterMode }, set: { prefs.typewriterMode = $0 })
    }

    private var bulletBinding: Binding<MarkdownEditingStyle.UnorderedBullet> {
        Binding(get: { prefs.unorderedBullet }, set: { prefs.unorderedBullet = $0 })
    }

    private var boldBinding: Binding<MarkdownEditingStyle.EmphasisMarker> {
        Binding(get: { prefs.boldMarker }, set: { prefs.boldMarker = $0 })
    }

    private var italicBinding: Binding<MarkdownEditingStyle.EmphasisMarker> {
        Binding(get: { prefs.italicMarker }, set: { prefs.italicMarker = $0 })
    }

    private var caretBinding: Binding<CaretStyle> {
        Binding(get: { prefs.caretStyle }, set: { prefs.caretStyle = $0 })
    }

    private var indentBinding: Binding<DemoPreferences.IndentPreference> {
        Binding(get: { prefs.indentPreference }, set: { prefs.indentPreference = $0 })
    }

    private var tabWidthBinding: Binding<Int> {
        Binding(get: { prefs.tabWidth }, set: { prefs.tabWidth = $0 })
    }
}

private extension View {
    @ViewBuilder
    func groupedSettingsForm() -> some View {
        if #available(macOS 13.0, *) {
            formStyle(.grouped)
        } else {
            self
        }
    }
}
