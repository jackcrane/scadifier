import SwiftUI

/// Ways to start on the left, what was worked on lately on the right.
struct WelcomeView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 0) {
            start
                .frame(width: 320)
            Divider()
                .ignoresSafeArea()
            RecentList { entry in
                inWindow { $0.open(recent: entry) }
            }
            .frame(width: 400)
            // Up into the title bar, which is empty on this side.
            .ignoresSafeArea(edges: .top)
            .background { Color.sidebarGray.ignoresSafeArea() }
        }
        // Under the title bar, which has nothing in it to make room for.
        .frame(height: 420)
    }

    private var start: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 104, height: 104)
                .accessibilityHidden(true)
            Text(verbatim: "Scadifier")
                .font(.system(size: 28, weight: .bold))
                .padding(.top, 8)
            Text("Version \(Self.version)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            VStack(spacing: 6) {
                WelcomeAction(
                    title: "New File",
                    detail: "Start a single .scad file"
                ) {
                    inWindow { $0.newDocument() }
                }
                WelcomeAction(
                    title: "New Project…",
                    detail: "Make a folder for several files",
                    symbol: "folder.badge.plus"
                ) {
                    guard let folder = Workspace.chooseNewProject() else { return }
                    inWindow { $0.openNewProject(folder) }
                }
                WelcomeAction(title: "Open…", detail: "Open a file or a project folder", symbol: "folder") {
                    let urls = Workspace.chooseFiles()
                    guard !urls.isEmpty else { return }
                    inWindow { workspace in
                        for url in urls { workspace.open(url) }
                    }
                }
            }
            .padding(.top, 26)
        }
        .padding(.horizontal, 24)
        .frame(maxHeight: .infinity)
    }

    private func inWindow(_ action: @escaping (Workspace) -> Void) {
        Workspace.inWindow(openWindow, action)
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

#Preview {
    WelcomeView()
}
