import Foundation

enum CompilerState: Equatable {
    case unavailable
    case waiting
    case checking
    case finished
    case failed(String)
}

/// What the status bar shows.
@Observable
final class EditorStatus {
    var line = 1
    var column = 1
    var errorCount = 0
    var warningCount = 0
    var compiler = CompilerState.unavailable
    /// Compiler messages that name no line of this file.
    var unplaced: [CompilerDiagnostic] = []
    /// Everything wrong with the file, in the order the Errors panel lists it.
    var problems: [Problem] = []
    /// What the last check's `echo()` calls printed, for the Logs panel.
    var logs: [LogEntry] = []
    /// An `echo` whose entry the Logs panel is asked to show.
    var logReveal: LogReveal?
    /// The last request the panel has answered.
    @ObservationIgnored var answeredReveal: LogReveal.ID?

    /// Whether there is a request still to be answered.
    var isRevealPending: Bool { logReveal.map { $0.id != answeredReveal } ?? false }
}
