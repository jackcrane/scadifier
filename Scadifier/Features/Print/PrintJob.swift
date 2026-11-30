import AppKit
import PDFKit
import SwiftUI

/// Printing a window's model. It is first asked whether to 3D print it or to draw it;
/// a drawing goes through our own panel and then the system print dialog.
enum PrintJob {
    /// - Parameter startsPrinting: go straight to the 3D print.
    static func run(for workspace: Workspace, startsPrinting: Bool = false) {
        guard workspace.hasOpenFile, let window = workspace.window, window.attachedSheet == nil else {
            return
        }
        let tab = workspace.activeTab
        let sheet = NSWindow(contentViewController: NSViewController())
        let chooser = PrintChooser(
            part: (tab.name as NSString).deletingPathExtension,
            startsPrinting: startsPrinting
        ) {
            try await BambuStudio.open(tab)
        } finish: { [weak window, weak sheet] draws in
            guard let window, let sheet else { return }
            window.endSheet(sheet, returnCode: draws ? .OK : .cancel)
        }
        sheet.contentViewController = NSHostingController(rootView: chooser)
        window.beginSheet(sheet) { [weak window] response in
            guard response == .OK, let window else { return }
            showDrawingPanel(for: tab, of: workspace, over: window)
        }
    }

    /// Shows our panel over the window, and the system dialog once Next is chosen.
    private static func showDrawingPanel(for tab: DocumentTab, of workspace: Workspace, over window: NSWindow)
    {
        let info = DrawingInfo(
            name: UserDefaults.standard.string(forKey: PreferenceKey.drawingAuthor) ?? NSFullUserName(),
            date: Date.now.formatted(date: .abbreviated, time: .omitted),
            part: (tab.name as NSString).deletingPathExtension,
            project: workspace.project?.root.lastPathComponent ?? ""
        )
        // Landscape, whatever way up the paper is set.
        let size = NSPrintInfo.shared.paperSize
        let paper = CGSize(width: max(size.width, size.height), height: min(size.width, size.height))

        var drawing: PDFDocument?
        let sheet = NSWindow(contentViewController: NSViewController())
        let panel = PrintPanel(viewer: tab.viewer, paper: paper, info: info) {
            [weak window, weak sheet] document in
            guard let window, let sheet else { return }
            drawing = document
            window.endSheet(sheet, returnCode: document == nil ? .cancel : .OK)
        }
        sheet.contentViewController = NSHostingController(rootView: panel)
        window.beginSheet(sheet) { [weak window] response in
            guard response == .OK, let window, let drawing else { return }
            showSystemDialog(for: drawing, over: window)
        }
    }

    private static func showSystemDialog(for document: PDFDocument, over window: NSWindow) {
        // A copy, so that one job's choices do not carry into the shared settings.
        guard let info = NSPrintInfo.shared.copy() as? NSPrintInfo else { return NSSound.beep() }
        info.orientation = .landscape
        // The page has its own margins, and must keep its size to be true to scale.
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        guard
            let operation = document.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false)
        else { return NSSound.beep() }
        operation.printPanel.options.subtract([.showsPaperSize, .showsOrientation, .showsScaling])
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}
