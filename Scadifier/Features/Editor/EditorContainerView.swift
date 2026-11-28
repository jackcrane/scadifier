import AppKit

/// Lays out the gutter beside the scrolling text, with the minimap floating on top.
final class EditorContainerView: NSView {
    let gutter: GutterView
    let scrollView: NSScrollView
    let minimap: MinimapView

    init(gutter: GutterView, scrollView: NSScrollView, minimap: MinimapView) {
        self.gutter = gutter
        self.scrollView = scrollView
        self.minimap = minimap
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        addSubview(scrollView)
        addSubview(gutter)
        addSubview(minimap, positioned: .above, relativeTo: scrollView)
        minimap.wantsLayer = true  // composites above the scrolling text
        gutter.clipsToBounds = true
        minimap.clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let gutterWidth = gutter.preferredWidth
        // In narrow panes the minimap would cover too much of the text.
        minimap.isHidden = bounds.width < 380
        scrollView.hasVerticalScroller = minimap.isHidden
        gutter.frame = NSRect(x: 0, y: 0, width: gutterWidth, height: bounds.height)
        scrollView.frame = NSRect(
            x: gutterWidth,
            y: 0,
            width: max(0, bounds.width - gutterWidth),
            height: bounds.height
        )
        // The minimap floats over the text, which keeps the full width.
        minimap.frame = NSRect(
            x: bounds.width - MinimapView.width,
            y: 0,
            width: MinimapView.width,
            height: bounds.height
        )
        gutter.needsDisplay = true
        minimap.needsDisplay = true
    }
}
