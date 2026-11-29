import SwiftUI

/// The account page in a popup. Its cookies persist, so a login outlives the sheet.
struct LoginSheet: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    /// Changing this loads the page afresh.
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                WebView(url: url, failure: $failure)
                    .id(attempt)
                    .opacity(failure == nil ? 1 : 0)
                if let failure {
                    ContentUnavailableView {
                        Label("Can't load the login page", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(failure)
                    } actions: {
                        Button("Try Again") {
                            self.failure = nil
                            attempt += 1
                        }
                    }
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 400, height: 500)
    }
}
