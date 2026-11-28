import SwiftUI

/// Root view of the main window.
struct MainView: View {
    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            DetailView()
        }
        .frame(minWidth: 700, minHeight: 450)
    }
}

#Preview {
    MainView()
}
