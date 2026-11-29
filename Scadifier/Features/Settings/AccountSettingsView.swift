import SwiftUI

struct AccountSettingsView: View {
    @State private var isLoggingIn = false

    var body: some View {
        Form {
            LabeledContent("Account:") {
                Button("Log In…") { isLoggingIn = true }
                    .disabled(AccountPage.url == nil)
            }
        }
        .padding()
        .sheet(isPresented: $isLoggingIn) {
            if let url = AccountPage.url {
                LoginSheet(url: url)
            }
        }
    }
}

#Preview {
    AccountSettingsView()
}
