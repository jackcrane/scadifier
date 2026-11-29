import SwiftUI

/// Settings ▸ Assistant.
struct AgentSettingsView: View {
    @AppStorage(PreferenceKey.agentBudget) private var budget = 2.0
    @AppStorage(PreferenceKey.agentShowsCost) private var showsCost = true
    @AppStorage(PreferenceKey.agentShowsDetails) private var showsDetails = false

    var body: some View {
        Form {
            Picker("Stop a run at", selection: $budget) {
                ForEach([0.5, 1, 2, 5, 10], id: \.self) { amount in
                    Text(amount, format: .currency(code: "USD")).tag(amount)
                }
            }
            Toggle("Show estimated cost", isOn: $showsCost)
            Toggle("Show tool details", isOn: $showsDetails)
            Text(
                "The model and thinking setting are chosen in the AI sidebar and remembered. Your code, pictures of your model and your conversations are stored with your account and sent to the AI provider through Scadifier’s servers."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    AgentSettingsView()
}
