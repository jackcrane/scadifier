import SwiftUI

/// Menu bar commands for the app. Add new menus and menu items here.
struct AppCommands: Commands {
    @FocusedValue(\.viewer) private var viewer

    var body: some Commands {
        SidebarCommands()
        ToolbarCommands()
        CommandMenu("Model") {
            Button("Render") { viewer?.render() }
                .keyboardShortcut("r")
                .disabled(viewer == nil)
            Button("Zoom to Fit") { viewer?.zoomToFit() }
                .keyboardShortcut("0")
                .disabled(viewer == nil)
        }
    }
}

extension FocusedValues {
    /// The viewer of the frontmost window.
    @Entry var viewer: ViewerModel?
}
