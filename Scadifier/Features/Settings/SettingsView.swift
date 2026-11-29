import SwiftUI

/// Root of the Settings window. Each tab lives in its own file.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsView()
            }
            Tab("Account", systemImage: "person") {
                AccountSettingsView()
            }
            Tab("Assistant", systemImage: "sparkles") {
                AgentSettingsView()
            }
            Tab("Compiler", systemImage: "hammer") {
                CompilerSettingsView()
            }
        }
        .frame(width: 450)
        .scenePadding()
    }
}

#Preview {
    SettingsView()
}
