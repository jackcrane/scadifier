/// The sidebar's panels, in the order their tabs appear.
enum SidebarTab: String, CaseIterable, Identifiable {
    case outline
    case errors
    case logs
    case git
    case ai

    var id: Self { self }

    var title: String {
        switch self {
        case .outline: "Outline"
        case .errors: "Errors"
        case .logs: "Logs"
        case .git: "Git"
        case .ai: "AI"
        }
    }

    var symbol: String {
        switch self {
        case .outline: "cube"
        case .errors: "exclamationmark.triangle"
        case .logs: "text.alignleft"
        case .git: "arrow.triangle.branch"
        case .ai: "sparkles"
        }
    }
}
