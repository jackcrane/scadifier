import Foundation

/// What one window works on: the editor, and the viewer that follows its text.
final class Workspace {
    // Lazy: SwiftUI builds a new state value on every refresh and discards it.
    private(set) lazy var editor: EditorController = {
        let editor = EditorController(text: Workspace.initialText())
        editor.onTextChange = { [weak self] in self?.viewer.sourceChanged() }
        editor.onHighlightChange = { [weak self] in self?.viewer.sourceChanged() }
        return editor
    }()

    private(set) lazy var viewer: ViewerModel = {
        let viewer = ViewerModel()
        viewer.source = { [weak self] in self?.editor.text ?? "" }
        viewer.highlight = { [weak self] in self?.editor.addingHighlights(to: $0) ?? $0 }
        return viewer
    }()

    private(set) lazy var agent: AgentModel = {
        let agent = AgentModel(project: editor)
        // A different model altogether wants framing afresh.
        agent.onRewrite = { [weak self] in self?.viewer.fitNextRender() }
        agent.viewer = viewer
        viewer.isMarkupRequested = { [weak agent] in agent?.question?.name == "request_markup" }
        viewer.sendRequestedMarkup = { [weak agent] in agent?.sendMarkup() }
        return agent
    }()

    /// Picks up the compiler chosen in Settings.
    func loadCompiler() {
        let compiler = CompilerAccess.backend()
        editor.compiler = compiler
        viewer.backend = compiler
    }

    private static func initialText() -> String {
        #if DEBUG
            // Lets a large file be loaded for profiling: SCADIFIER_OPEN=generate:5000
            if let request = ProcessInfo.processInfo.environment["SCADIFIER_OPEN"],
                request.hasPrefix("generate:"), let count = Int(request.dropFirst(9))
            {
                return (0..<count / 10).map { index in
                    """
                    // Part \(index)
                    module part_\(index)(size = 10, label = "p\(index)") {
                        difference() {
                            cube([size, size, size / 2], center = true);
                            translate([0, 0, 1])
                                cylinder(h = size, r = size / 4, $fn = 32);
                        }
                    }
                    part_\(index)(size = \(index % 20 + 5));


                    """
                }.joined()
            }
        #endif
        return SampleDocument.text
    }
}
