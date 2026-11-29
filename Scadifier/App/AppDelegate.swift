import AppKit

/// Asks about unsaved changes before the app quits.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Workspace.all.allSatisfy { $0.confirmClosingAll() } ? .terminateNow : .terminateCancel
    }
}
