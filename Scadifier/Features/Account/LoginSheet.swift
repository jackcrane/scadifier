import SwiftUI

/// The account page in a popup, which closes itself once someone logs in.
struct LoginSheet: View {
    let url: URL
    /// Receives the new session's token.
    let onLogin: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    /// Changing this loads the page afresh.
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                WebView(url: url, failure: $failure) { token in
                    onLogin(token)
                    dismiss()
                }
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
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 300, height: 390)
    }
}
