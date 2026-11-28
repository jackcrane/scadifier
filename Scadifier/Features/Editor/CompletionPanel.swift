import AppKit
import SwiftUI

@Observable
final class CompletionModel {
    var items: [Symbol] = []
    var selection = 0 {
        didSet { if selection != oldValue { onSelectionChange() } }
    }
    @ObservationIgnored var onSelectionChange: () -> Void = {}
    var theme = EditorTheme.scadifier
    /// Documentation alone, shown while typing a call's arguments.
    var isHelpOnly = false
    /// Off for help shown while typing, which should cover as little code as it can.
    var showsPreview = true

    var selected: Symbol? {
        items.indices.contains(selection) ? items[selection] : nil
    }

    func move(by amount: Int) {
        guard !items.isEmpty else { return }
        selection = (selection + amount + items.count) % items.count
    }
}

/// The floating completion list and documentation. It never takes keyboard focus;
/// the text view forwards navigation keys to it.
final class CompletionPanel {
    static let listWidth: CGFloat = 180
    static let documentationWidth: CGFloat = 300
    /// The least height of the list; documentation may need more.
    static let listHeight: CGFloat = 148

    let model = CompletionModel()
    var onAccept: () -> Void = {}

    private var panel: NSPanel?
    private var anchor = NSRect.zero
    /// Where the panel is on screen, while it is.
    var frame: NSRect? { isVisible ? panel?.frame : nil }

    init() {
        model.onSelectionChange = { [weak self] in
            guard let self, self.isVisible, let parent = self.panel?.parent else { return }
            self.reposition(anchor: self.anchor, parent: parent)
        }
    }

    var isVisible: Bool { panel?.isVisible == true }

    /// Tall enough that the documentation never needs scrolling.
    private var currentSize: NSSize {
        let documentation = model.selected.map { symbol in
            let view = DocumentationView(
                symbol: symbol,
                theme: model.theme,
                showsPreview: model.showsPreview
            )
            let width = DocumentationView.width(for: symbol, showsPreview: model.showsPreview)
            let fitting = NSSize(width: width, height: 10_000)
            let height = NSHostingController(rootView: view).sizeThatFits(in: fitting).height
            return NSSize(width: width, height: height.rounded(.up))
        }
        let size = documentation ?? NSSize(width: Self.documentationWidth, height: 0)
        if model.isHelpOnly { return size }
        return NSSize(
            width: Self.listWidth + 1 + size.width,
            height: max(Self.listHeight, size.height)
        )
    }

    /// - Parameter anchor: the replaced prefix, in screen coordinates.
    func show(items: [Symbol], anchor: NSRect, parent: NSWindow, theme: EditorTheme) {
        let keep = model.selected?.id
        model.theme = theme
        model.isHelpOnly = false
        model.showsPreview = true
        model.items = items
        model.selection = items.firstIndex { $0.id == keep } ?? 0
        present(anchor: anchor, parent: parent)
    }

    /// Documentation alone. - Parameter anchor: the name it is about.
    func showHelp(
        _ symbol: Symbol,
        anchor: NSRect,
        parent: NSWindow,
        theme: EditorTheme,
        showsPreview: Bool = true
    ) {
        model.showsPreview = showsPreview
        model.theme = theme
        model.isHelpOnly = true
        model.items = [symbol]
        model.selection = 0
        present(anchor: anchor, parent: parent)
    }

    func reposition(anchor: NSRect, parent: NSWindow) {
        guard let panel else { return }
        self.anchor = anchor
        let size = currentSize
        var origin = NSPoint(x: anchor.minX - 28, y: anchor.minY - size.height - 3)
        if let screen = (parent.screen ?? NSScreen.main)?.visibleFrame {
            if origin.y < screen.minY { origin.y = anchor.maxY + 3 }
            origin.x = max(screen.minX + 4, min(origin.x, screen.maxX - size.width - 4))
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func present(anchor: NSRect, parent: NSWindow) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        reposition(anchor: anchor, parent: parent)
        if !panel.isVisible {
            panel.alphaValue = 0
            parent.addChildWindow(panel, ordered: .above)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                panel.animator().alphaValue = 1
            }
        }
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: currentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        let host = FirstMouseHostingView(
            rootView: CompletionView(model: model) { [weak self] in self?.onAccept() }
        )
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}

/// Lets rows and links respond to the first click in a window that is never key.
/// Deliberately not generic: a generic `NSHostingView` subclass crashes the
/// optimizer in Swift 6.3.
private final class FirstMouseHostingView: NSHostingView<CompletionView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
