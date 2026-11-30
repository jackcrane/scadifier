import SwiftUI

/// What stands in for a feature that needs an account: an icon, what it is for, and
/// a button that logs in.
struct SignInPrompt: View {
    let icon: String
    let message: LocalizedStringKey

    @State private var isShowingLogin = false
    private let account = AccountModel.shared

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(message)
                .font(ChatStyle.body)
                .multilineTextAlignment(.center)
            Button("Log In…") { isShowingLogin = true }
                .controlSize(.regular)
                .buttonStyle(.borderedProminent)
                .disabled(AccountPage.loginURL == nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
        .sheet(isPresented: $isShowingLogin) {
            if let url = AccountPage.loginURL {
                LoginSheet(url: url) { token in
                    Task { await account.logIn(refreshToken: token) }
                }
            }
        }
    }
}

#Preview {
    SignInPrompt(icon: "ruler", message: "Log in to check wall thickness.")
        .frame(width: 400, height: 300)
}
