import SwiftUI

struct AccountSettingsView: View {
    @State private var account = AccountModel()
    @State private var isShowingLogin = false

    var body: some View {
        Form {
            LabeledContent("Status:") {
                if account.isLoggedIn {
                    Label("Logged in", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("Not logged in")
                }
            }
            if let profile = account.profile {
                LabeledContent("Name:", value: profile.user.name)
                LabeledContent("Email:", value: profile.user.email)
                LabeledContent("Member since:") {
                    Text(profile.user.createdAt, format: .dateTime.year().month(.wide).day())
                }
                LabeledContent("Logged in until:") {
                    Text(profile.session.expiresAt, format: .dateTime.year().month(.wide).day())
                }
            }
            HStack {
                if account.isLoggedIn {
                    Button("Log Out") {
                        Task { await account.logOut() }
                    }
                } else {
                    Button("Log In…") { isShowingLogin = true }
                        .disabled(AccountPage.url == nil)
                }
                if account.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .disabled(account.isBusy)
            if let failure = account.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding()
        .task { await account.refresh() }
        .sheet(isPresented: $isShowingLogin) {
            if let url = AccountPage.url {
                LoginSheet(url: url) { token in
                    Task { await account.logIn(refreshToken: token) }
                }
            }
        }
    }
}

#Preview {
    AccountSettingsView()
}
