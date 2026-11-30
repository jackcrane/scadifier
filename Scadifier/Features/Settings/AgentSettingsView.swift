import SwiftUI

/// Settings ▸ Assistant.
struct AgentSettingsView: View {
    @AppStorage(PreferenceKey.agentShowsCost) private var showsCost = true
    @AppStorage(PreferenceKey.agentShowsDetails) private var showsDetails = false
    @AppStorage(PreferenceKey.agentSharesDiagnostics) private var sharesDiagnostics = true

    private let account = AccountModel.shared
    @State private var usage: AgentClient.Usage?
    @State private var isLoadingUsage = false
    @State private var isSubscribing = false

    var body: some View {
        Form {
            LabeledContent("Usage this billing period") {
                if let usage {
                    if usage.isSubscribed {
                        Text("\(Self.percentUsed(usage.periodPercent)) used")
                            .textSelection(.enabled)
                    } else {
                        Button("Not subscribed") { isSubscribing = true }
                            .buttonStyle(.link)
                            .help("Subscribe")
                    }
                } else if isLoadingUsage {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(account.isLoggedIn ? "Unavailable" : "Not logged in")
                        .foregroundStyle(.secondary)
                }
            }
            if usage?.isSubscribed == false {
                Button("Subscribe for $5 a month") { isSubscribing = true }
            }
            if let usage, usage.topUpBalanceUSD > 0 {
                LabeledContent("Top-up balance") {
                    Text(usage.topUpBalanceUSD, format: .currency(code: "USD"))
                        .textSelection(.enabled)
                }
            }
            Toggle("Show estimated cost", isOn: $showsCost)
            Toggle("Show tool details", isOn: $showsDetails)
            Toggle("Share diagnostics", isOn: $sharesDiagnostics)
        }
        .sheet(isPresented: $isSubscribing, onDismiss: { Task { await loadUsage() } }) {
            TopUpSheet(page: AccountPage.subscribeURL)
        }
        // Again after logging in or out.
        .task(id: account.userID) { await loadUsage() }
    }

    /// Rounded down, so it reads 100% only once the limit is reached.
    private static func percentUsed(_ percent: Double) -> String {
        let whole = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        if percent > 0 && percent < 1 { return "<" + 0.01.formatted(whole) }
        return (percent.rounded(.down) / 100).formatted(whole)
    }

    private func loadUsage() async {
        usage = nil
        guard account.isLoggedIn, let server = AccountPage.url else { return }
        isLoadingUsage = true
        defer { isLoadingUsage = false }
        let account = account
        let client = AgentClient(server: server) { fresh in await account.accessToken(forceRefresh: fresh) }
        usage = try? await client.usage()
    }
}

#Preview {
    AgentSettingsView()
}
