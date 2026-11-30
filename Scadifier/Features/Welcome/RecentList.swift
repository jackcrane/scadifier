import SwiftUI

/// The files and project folders opened lately.
struct RecentList: View {
    let open: (RecentFiles.Entry) -> Void

    private let recents = RecentFiles.shared
    @State private var filter = ""
    /// When each was last written, by path.
    @State private var dates: [String: Date] = [:]
    /// Paths of those that are no longer there.
    @State private var missing: Set<String> = []

    private var shown: [RecentFiles.Entry] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        return query.isEmpty
            ? recents.entries : recents.entries.filter { $0.path.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Recent")
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 6)
            if recents.entries.isEmpty {
                OutlineEmptyState(
                    symbol: "clock",
                    title: "Nothing Recent",
                    message: "Files and projects you open are listed here."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(shown) { entry in
                            RecentRow(
                                entry: entry,
                                modified: dates[entry.path],
                                isMissing: missing.contains(entry.path)
                            ) {
                                open(entry)
                            }
                            .contextMenu {
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                                }
                                Button("Remove from Recent") { recents.forget(path: entry.path) }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                OutlineFilterField(text: $filter)
            }
        }
        .task(id: recents.entries) { readDates() }
    }

    private func readDates() {
        missing = []
        for entry in recents.entries {
            let url = recents.resolve(entry)
            let accessed = url?.startAccessingSecurityScopedResource() == true
            defer { if accessed { url?.stopAccessingSecurityScopedResource() } }
            let date = url.flatMap {
                (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date
            }
            dates[entry.path] = date
            if date == nil { missing.insert(entry.path) }
        }
    }
}
