import SwiftUI

/// A web page about paying, already logged in: the one for raising the usage
/// limit unless another is given.
struct TopUpSheet: View {
    var page = AccountPage.topUpURL
    @Environment(\.dismiss) private var dismiss
    @State private var cookies: [HTTPCookie]?
    @State private var failure: String?
    /// Changing this tries afresh.
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let failure {
                    ContentUnavailableView {
                        Label("Can't load the page", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(failure)
                    } actions: {
                        Button("Try Again") {
                            self.failure = nil
                            cookies = nil
                            attempt += 1
                        }
                    }
                } else if let cookies, let url = page {
                    WebView(url: url, cookies: cookies, failure: $failure) { _ in }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 360, height: 520)
        .task(id: attempt) {
            do {
                cookies = try await AccountModel.shared.webCookies()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
