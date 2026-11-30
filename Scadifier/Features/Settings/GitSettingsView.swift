import SwiftUI

struct GitSettingsView: View {
    @AppStorage(PreferenceKey.gitName) private var name = ""
    @AppStorage(PreferenceKey.gitEmail) private var email = ""
    @State private var servers = GitSettings().servers
    /// What the user's own git has for a name and email.
    @State private var configured: (name: String?, email: String?)

    private var isBundled: Bool { GitInstallation.current?.isBundled != false }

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
            if isBundled {
                TextField("Name:", text: $name)
                TextField("Email:", text: $email)
                note("Used only where git's own configuration has no name and email.")
            } else {
                LabeledContent("Name:") { value(configured.name) }
                LabeledContent("Email:") { value(configured.email) }
                note("From your git configuration. Change them with git config.")
            }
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
        .task {
            guard !isBundled, let git = GitInstallation.current else { return }
            configured = (await git.globalSetting("user.name"), await git.globalSetting("user.email"))
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private func value(_ text: String?) -> some View {
        Text(text ?? String(localized: "Not set"))
            .foregroundStyle(text == nil ? .secondary : .primary)
            .textSelection(.enabled)
    }
}

#Preview {
    GitSettingsView()
}
