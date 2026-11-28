import SwiftUI

struct DetailView: View {
    var body: some View {
        ContentUnavailableView(
            "Nothing Here Yet",
            systemImage: "doc.text",
            description: Text("Scadifier's content will appear here.")
        )
    }
}

#Preview {
    DetailView()
}
