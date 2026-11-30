import Foundation

/// The web pages that register and log in, served by `api/`.
enum AccountPage {
    /// Set by `SCADIFIER_WEB_URL` in the build settings.
    static let url: URL? = (Bundle.main.object(forInfoDictionaryKey: "ScadifierWebURL") as? String)
        .flatMap(URL.init(string:))

    /// The page the login sheet opens, which links to registration.
    static let loginURL = url?.appending(path: "login")

    /// Goes straight on to Stripe Checkout for the subscription.
    static let subscribeURL = url.flatMap { URL(string: "account#subscribe", relativeTo: $0)?.absoluteURL }

    /// Where a user raises their usage limit.
    static let topUpURL = url.flatMap { URL(string: "account#top-up", relativeTo: $0)?.absoluteURL }

    /// Whether a web page's origin is that of `url`. A port of 0 means the default one.
    static func hasOrigin(scheme: String, host: String, port: Int, of url: URL) -> Bool {
        scheme == url.scheme && host == url.host() && port == url.port ?? 0
    }
}
