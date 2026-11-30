import SwiftUI

/// A recent file or folder: its name, where it is and when it was last written.
struct RecentRow: View {
    let entry: RecentFiles.Entry
    let modified: Date?
    var isMissing = false
    let open: () -> Void

    @State private var isHovered = false

    private var isFolder: Bool { entry.url.pathExtension.lowercased() != "scad" }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                icon
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.url.lastPathComponent)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(location)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if isMissing {
                    Text("Not found")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else if let modified {
                    Text(modified, format: .relative(presentation: .named))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .opacity(isMissing ? 0.55 : 1)
            .padding(.horizontal, 10)
            .frame(height: 44)
            .background(.primary.opacity(isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(entry.path)
    }

    @ViewBuilder private var icon: some View {
        if isFolder {
            // Outlined over a faint fill, to match the file's mark.
            ZStack {
                Image(systemName: "folder.fill")
                    .opacity(0.2)
                Image(systemName: "folder")
            }
            .font(.system(size: 17))
            .foregroundStyle(.secondary)
        } else {
            SCADFileIcon(size: 19)
                .foregroundStyle(.secondary)
        }
    }

    /// The folder it is in, with the home folder as `~`. The system's own shorthand
    /// would use the sandbox's home instead.
    private var location: String {
        let folder = entry.url.deletingLastPathComponent().path
        let home = "/Users/\(NSUserName())"
        return folder.hasPrefix(home) ? "~" + folder.dropFirst(home.count) : folder
    }
}
