import SwiftUI

/// Root of the Settings window. Each tab lives in its own file.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsView()
            }
        }
        .frame(width: 450)
        .scenePadding()
    }
}

#Preview {
    SettingsView()
}
