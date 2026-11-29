import SwiftUI

/// The conversation's few type sizes and spacings, so every part of it matches.
enum ChatStyle {
    /// What is said.
    static let body = Font.system(size: 12)
    /// What was done, and the small print.
    static let detail = Font.system(size: 11)
    static let heading = Font.system(size: 11, weight: .semibold)

    /// Between turns, and between the steps of one.
    static let gap: CGFloat = 10
    static let stepGap: CGFloat = 3
    static let radius: CGFloat = 8
}

extension View {
    /// The framed boxes of the conversation: questions, results and answers.
    func chatCard() -> some View {
        padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: ChatStyle.radius))
    }
}
