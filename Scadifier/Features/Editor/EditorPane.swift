import SwiftUI

/// Left pane of the main window: the code editor.
struct EditorPane: View {
    let controller: EditorController

    var body: some View {
        VStack(spacing: 0) {
            CodeEditorView(controller: controller)
            EditorStatusBar(controller: controller)
        }
    }
}

#Preview {
    EditorPane(controller: EditorController(text: SampleDocument.text))
}
