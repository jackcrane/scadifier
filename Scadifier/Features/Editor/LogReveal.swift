import Foundation

/// A request to show what one `echo` printed. Each is its own, so that asking for
/// the same one again shows it again.
struct LogReveal: Equatable, Identifiable {
    let id = UUID()
    /// The `LogEntry.number` asked for.
    var number: Int
}
