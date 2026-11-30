import SwiftUI

/// Settings ▸ Assistant.
struct AgentSettingsView: View {
    @AppStorage(PreferenceKey.agentBudget) private var budget = 2.0
    @AppStorage(PreferenceKey.agentShowsCost) private var showsCost = true
    @AppStorage(PreferenceKey.agentShowsDetails) private var showsDetails = false
    @AppStorage(PreferenceKey.agentSharesDiagnostics) private var sharesDiagnostics = true

    private let account = AccountModel.shared
    @State private var monthCost: Double?
    @State private var isLoadingCost = false

    var body: some View {
        Form {
            LabeledContent("Usage this month") {
                if let monthCost {
                    Text(monthCost, format: .currency(code: "USD"))
                        .textSelection(.enabled)
                } else if isLoadingCost {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(account.isLoggedIn ? "Unavailable" : "Not logged in")
                        .foregroundStyle(.secondary)
                }
            }
            .help("Estimated, month to date. Months start at midnight UTC.")
            Picker("Stop a run at", selection: $budget) {
                ForEach([0.5, 1, 2, 5, 10], id: \.self) { amount in
                    Text(amount, format: .currency(code: "USD")).tag(amount)
                }
            }
            Toggle("Show estimated cost", isOn: $showsCost)
            Toggle("Show tool details", isOn: $showsDetails)
            Toggle("Share diagnostics", isOn: $sharesDiagnostics)
        }
        // Again after logging in or out.
        .task(id: account.userID) { await loadMonthCost() }
    }

    private func loadMonthCost() async {
        monthCost = nil
        guard account.isLoggedIn, let server = AccountPage.url else { return }
        isLoadingCost = true
        defer { isLoadingCost = false }
        let account = account
        let client = AgentClient(server: server) { fresh in await account.accessToken(forceRefresh: fresh) }
        monthCost = try? await client.monthCostUSD()
    }
}

#Preview {
    AgentSettingsView()
}
