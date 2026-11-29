import SwiftUI
import WebKit

/// A web page. SwiftUI's own `WebView` needs a newer macOS than the app does.
struct WebView: NSViewRepresentable {
    let url: URL
    /// Why the page could not be loaded.
    @Binding var failure: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(failure: $failure)
    }

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding private var failure: String?

        init(failure: Binding<String?>) {
            _failure = failure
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
