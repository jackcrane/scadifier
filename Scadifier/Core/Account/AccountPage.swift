import Foundation

/// The web page that registers, logs in and shows the account, served by `api/`.
enum AccountPage {
    /// Set by `SCADIFIER_WEB_URL` in the build settings.
    static let url: URL? = (Bundle.main.object(forInfoDictionaryKey: "ScadifierWebURL") as? String)
        .flatMap(URL.init(string:))
}
