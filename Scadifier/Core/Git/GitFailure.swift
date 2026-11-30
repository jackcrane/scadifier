import Foundation

/// Why something git was asked to do did not happen.
nonisolated enum GitFailure: LocalizedError, Equatable {
    case unavailable
    /// There is no name and email to commit under.
    case needsIdentity
    /// The remote wants a login it was not given, or refused the one it was.
    case needsCredential(server: String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "No git was found, and none is included in this build.")
        case .needsIdentity: String(localized: "Set the name and email your commits are made under.")
        case .needsCredential(let server): String(localized: "\(server) needs you to log in.")
        case .message(let text): text
        }
    }
}
