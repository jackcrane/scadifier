import Foundation

/// The web page that registers, logs in and shows the account, served by `api/`.
enum AccountPage {
    /// Set by `SCADIFIER_WEB_URL` in the build settings.
    static let url: URL? = (Bundle.main.object(forInfoDictionaryKey: "ScadifierWebURL") as? String)
        .flatMap(URL.init(string:))

    /// Whether a web page's origin is that of `url`. A port of 0 means the default one.
    static func hasOrigin(scheme: String, host: String, port: Int, of url: URL) -> Bool {
        scheme == url.scheme && host == url.host() && port == url.port ?? 0
    }
}
