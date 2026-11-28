import SwiftUI

/// The sidebar's Logs (echo output) panel.
struct LogsSidebarView: View {
    var body: some View {
        Text("Logs")
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
    }
}

#Preview {
    LogsSidebarView()
}
