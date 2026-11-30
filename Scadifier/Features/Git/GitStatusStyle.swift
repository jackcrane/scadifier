import SwiftUI

/// The letter and color a file's git status is shown with, as in VS Code.
extension GitSnapshot.Change.Kind {
    var letter: String {
        switch self {
        case .modified: "M"
        case .added: "A"
        case .deleted: "D"
        case .renamed: "R"
        case .untracked: "U"
        case .conflicted: "!"
        }
    }

    var color: Color {
        switch self {
        case .modified: ThemeColor(0x895503, 0xE2C08D).color
        case .added, .untracked, .renamed: ThemeColor(0x1A7F37, 0x73C991).color
        case .deleted: ThemeColor(0xAD0707, 0xC74E39).color
        case .conflicted: ThemeColor(0xAD0707, 0xE4676B).color
        }
    }
}
