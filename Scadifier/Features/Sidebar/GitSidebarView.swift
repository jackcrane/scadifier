import SwiftUI

/// The sidebar's Git panel.
struct GitSidebarView: View {
    var body: some View {
        Text("Git")
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
    }
}

#Preview {
    GitSidebarView()
}
