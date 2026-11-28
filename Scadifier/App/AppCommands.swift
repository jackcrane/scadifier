import SwiftUI

/// Menu bar commands for the app. Add new menus and menu items here.
struct AppCommands: Commands {
    var body: some Commands {
        SidebarCommands()
        ToolbarCommands()
    }
}
