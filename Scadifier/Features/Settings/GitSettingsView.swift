import SwiftUI

struct GitSettingsView: View {
    @AppStorage(PreferenceKey.gitName) private var name = ""
    @AppStorage(PreferenceKey.gitEmail) private var email = ""
    @State private var servers = GitSettings().servers

    private var installation: String {
        guard let git = GitInstallation.current else { return String(localized: "Not found") }
        return git.isBundled ? String(localized: "Included with Scadifier") : git.executable.path
    }

    var body: some View {
        Form {
            LabeledContent("Git:") {
                Text(installation)
                    .textSelection(.enabled)
            }
            TextField("Name:", text: $name)
            TextField("Email:", text: $email)
            Text("Used only where git's own configuration has no name and email.")
                .font(.callout)
                .foregroundStyle(.secondary)
            LabeledContent("Logins:") {
                VStack(alignment: .leading) {
                    if servers.isEmpty {
                        Text("None saved")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(servers, id: \.self) { server in
                        HStack {
                            Text(server)
                            Button("Log Out") {
                                GitSettings().set(nil, for: server)
                                servers = GitSettings().servers
                            }
                        }
                    }
                }
            }
        }
        .padding()
        .onAppear { servers = GitSettings().servers }
    }
}

#Preview {
    GitSettingsView()
}
