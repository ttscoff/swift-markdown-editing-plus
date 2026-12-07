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
    }
}
