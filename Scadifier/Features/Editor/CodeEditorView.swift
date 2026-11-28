import SwiftUI

/// Puts an `EditorController`'s views into SwiftUI.
struct CodeEditorView: NSViewRepresentable {
    let controller: EditorController

    func makeNSView(context: Context) -> NSView {
        let view = controller.view!
        DispatchQueue.main.async {
            view.window?.makeFirstResponder(controller.textView)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
