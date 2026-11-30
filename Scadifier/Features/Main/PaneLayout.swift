import Foundation

/// Which of the editor and the viewer a window shows.
enum PaneLayout: String, CaseIterable, Identifiable {
    case editor, both, viewer

    var id: Self { self }

    var title: String {
        switch self {
        case .editor: String(localized: "Editor Only")
        case .both: String(localized: "Editor and Viewport")
        case .viewer: String(localized: "Viewport Only")
        }
    }

    var showsEditor: Bool { self != .viewer }
    var showsViewer: Bool { self != .editor }
}
