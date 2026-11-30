import SwiftUI

/// What stands in for a feature that needs a subscription: an icon, what it is for,
/// and a button that subscribes.
struct SubscribePrompt: View {
    let icon: String
    let message: LocalizedStringKey
    /// Called when the page for subscribing is closed, however it went.
    var onDismiss: () -> Void

    @State private var isSubscribing = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(message)
                .font(ChatStyle.body)
                .multilineTextAlignment(.center)
            Button("Subscribe for $5 a month") { isSubscribing = true }
                .controlSize(.regular)
                .buttonStyle(.borderedProminent)
                .disabled(AccountPage.subscribeURL == nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
        .sheet(isPresented: $isSubscribing, onDismiss: onDismiss) {
            TopUpSheet(page: AccountPage.subscribeURL)
        }
    }
}

#Preview {
    SubscribePrompt(icon: "ruler", message: "Subscribe to check wall thickness.") {}
        .frame(width: 400, height: 300)
}
