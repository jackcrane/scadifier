import SwiftUI

/// The branches and tags pointing at a commit.
struct GitRefBadges: View {
    let refs: [String]

    private struct Badge: Identifiable {
        var name: String
        var symbol: String
        var isCurrent = false

        var id: String { symbol + name }
    }

    private var badges: [Badge] {
        refs.compactMap { ref in
            var name = ref
            var isCurrent = false
            if name.hasPrefix("HEAD -> ") {
                name.removeFirst(8)
                isCurrent = true
            }
            if name.hasPrefix("refs/heads/") {
                return Badge(
                    name: String(name.dropFirst(11)),
                    symbol: "arrow.triangle.branch",
                    isCurrent: isCurrent
                )
            }
            if name.hasPrefix("refs/remotes/") {
                // A remote's HEAD only points at one of its branches.
                guard !name.hasSuffix("/HEAD") else { return nil }
                return Badge(name: String(name.dropFirst(13)), symbol: "cloud")
            }
            if name.hasPrefix("tag: refs/tags/") {
                return Badge(name: String(name.dropFirst(15)), symbol: "tag")
            }
            // Detached.
            return name == "HEAD" ? Badge(name: name, symbol: "mappin", isCurrent: true) : nil
        }
    }

    var body: some View {
        ForEach(badges) { badge in
            Label(badge.name, systemImage: badge.symbol)
                .labelStyle(.titleAndIcon)
                .font(.system(size: 10, weight: badge.isCurrent ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    badge.isCurrent ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.08),
                    in: Capsule()
                )
        }
    }
}
