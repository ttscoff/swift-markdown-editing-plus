import SwiftUI

struct ContentView: View {
    @ObservedObject var document: DemoDocument

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(document.windowTitle)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button("Ref Link") {
                    document.magicReference()
                }
                .help("Magic reference link (F6 / ⌃⌘R)")
                Button("Footnote") {
                    document.magicFootnote()
                }
                .help("Magic footnote (F7 / ⌃⌘F)")
                Text(document.isDirty ? "Unsaved" : "Saved")
                    .font(.caption)
                    .foregroundStyle(document.isDirty ? .orange : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)

            MarkdownEditorView(document: document)
        }
        .navigationTitle(document.windowTitle)
        .focusedObject(document)
    }
}
