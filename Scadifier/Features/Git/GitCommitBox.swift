import SwiftUI

/// The message of the next commit, and the button that makes it.
struct GitCommitBox: View {
    let workspace: Workspace
    @Bindable var git: GitModel
    let isDisabled: Bool

    var body: some View {
        VStack(spacing: 4) {
            TextField("Commit message", text: $git.message, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...5)
            Button {
                workspace.gitCommit()
            } label: {
                Text("Commit").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isDisabled)
        }
        .padding(.top, 6)
    }
}
