import SwiftUI

struct AccountSettingsView: View {
    private let account = AccountModel.shared
    @State private var isShowingLogin = false

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 10) {
            GridRow {
                Text("Status:")
                    .gridColumnAlignment(.trailing)
                if account.isLoggedIn {
                    Label("Logged in", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("Not logged in")
                }
            }
            if let profile = account.profile {
                GridRow {
                    Text("Email:")
                    Text(profile.user.email)
                        .textSelection(.enabled)
                }
                GridRow {
                    Text("Member since:")
                    Text(profile.user.createdAt, format: .dateTime.year().month(.wide).day())
                }
            }
            GridRow {
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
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
            }
            if let failure = account.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .gridCellColumns(2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .task { await account.refresh() }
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
    AccountSettingsView()
}
