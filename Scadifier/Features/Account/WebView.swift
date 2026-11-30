import SwiftUI
import WebKit

/// A web page. SwiftUI's own `WebView` needs a newer macOS than the app does.
struct WebView: NSViewRepresentable {
    let url: URL
    /// Set before the page loads.
    var cookies: [HTTPCookie] = []
    /// Why the page could not be loaded.
    @Binding var failure: String?
    /// Receives the token the page posts after a login.
    let onToken: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url, failure: $failure, onToken: onToken)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Keeps no cookies, so the page always starts logged out. The app holds the session.
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(context.coordinator, name: "scadifier")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        let store = configuration.websiteDataStore.httpCookieStore
        Task {
            for cookie in cookies { await store.setCookie(cookie) }
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let url: URL
        @Binding private var failure: String?
        private let onToken: (String) -> Void

        init(url: URL, failure: Binding<String?>, onToken: @escaping (String) -> Void) {
            self.url = url
            _failure = failure
            self.onToken = onToken
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            // Only the account page itself may log the app in.
            let origin = message.frameInfo.securityOrigin
            guard message.frameInfo.isMainFrame,
                AccountPage.hasOrigin(
                    scheme: origin.protocol,
                    host: origin.host,
                    port: origin.port,
                    of: url
                ),
                let token = message.body as? String, !token.isEmpty
            else { return }
            onToken(token)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: any Error
        ) {
            failure = error.localizedDescription
        }
    }
}
