import SwiftUI

struct GitSettingsView: View {
    @AppStorage(PreferenceKey.gitName) private var name = ""
    @AppStorage(PreferenceKey.gitEmail) private var email = ""
    @State private var servers = GitSettings().servers

    var body: some View {
        Form {
            TextField("Name:", text: $name)
            TextField("Email:", text: $email)
            Text("Recorded with each commit, unless a repository sets its own.")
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
