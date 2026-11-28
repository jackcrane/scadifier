import SwiftUI
import UniformTypeIdentifiers

/// Chooses which OpenSCAD build checks the code.
struct CompilerSettingsView: View {
    @AppStorage(PreferenceKey.compilerPath) private var path = ""
    @State private var isChoosing = false

    var body: some View {
        Form {
            LabeledContent("OpenSCAD:") {
                Text(path.isEmpty ? "Bundled with Scadifier" : path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path)
            }
            HStack {
                Button("Choose…") { isChoosing = true }
                Button("Use Bundled") { CompilerAccess.reset() }
                    .disabled(path.isEmpty)
            }
            Text(
                "You can use another OpenSCAD app or executable instead. "
                    + "Because Scadifier is sandboxed, it must be in the Applications folder."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if !path.isEmpty,
                CompilerLocator.locate(preferred: path, environment: [:])?.path.hasPrefix(path) != true
            {
                Label(
                    "macOS won't let Scadifier run this build, so the bundled one is used.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.callout)
                .foregroundStyle(.orange)
            }
        }
        .padding()
        .fileImporter(
            isPresented: $isChoosing,
            allowedContentTypes: [.application, .unixExecutable, .executable]
        ) { result in
            if case .success(let url) = result { CompilerAccess.choose(url) }
        }
    }
}

#Preview {
    CompilerSettingsView()
}
