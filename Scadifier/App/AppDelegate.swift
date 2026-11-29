import AppKit

/// Asks about unsaved changes before the app quits.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // The app has its own tabs; the system's window tabs would be a second set.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Workspace.all.allSatisfy { $0.confirmClosingAll() } ? .terminateNow : .terminateCancel
    }
}
