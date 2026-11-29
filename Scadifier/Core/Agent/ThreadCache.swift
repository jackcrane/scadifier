import CryptoKit
import Foundation

/// Conversations and their pictures on this Mac, one folder for each account. The
/// panel reads only from here, so it opens at once and works offline.
nonisolated struct ThreadCache: Sendable {
    let root: URL

    init(root: URL) {
        self.root = root
    }

    init(account: String) {
        let support = URL.applicationSupportDirectory.appending(path: "Scadifier/Agent")
        root = support.appending(path: Self.digest(Data(account.utf8)))
    }

    private var threads: URL { root.appending(path: "threads") }
    private var images: URL { root.appending(path: "images") }

    private func file(_ id: String) -> URL? {
        // Ids come from the server too, and must not name another file.
        guard UUID(uuidString: id) != nil else { return nil }
        return threads.appending(path: "\(id.lowercased()).json")
    }

    func load(_ id: String) -> LocalThread? {
        file(id).flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(LocalThread.self, from: $0) }
    }

    func save(_ thread: LocalThread) {
        guard let file = file(thread.summary.id) else { return }
        try? FileManager.default.createDirectory(at: threads, withIntermediateDirectories: true)
        try? JSONEncoder().encode(thread).write(to: file, options: .atomic)
    }

    func delete(_ id: String) {
        guard let thread = load(id), let file = file(id) else { return }
        try? FileManager.default.removeItem(at: file)
        let kept = Set(all().flatMap { $0.messages.flatMap { ContentBlock.fileIDs(in: $0.content) } })
        for message in thread.messages {
            for image in ContentBlock.fileIDs(in: message.content) where !kept.contains(image) {
                if let url = imageFile(image) { try? FileManager.default.removeItem(at: url) }
            }
        }
    }

    func all() -> [LocalThread] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: threads.path)) ?? []
        return names.compactMap { load(String($0.dropLast(".json".count))) }
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func imageID(for data: Data) -> String { "img_\(digest(data))" }

    private func imageFile(_ id: String) -> URL? {
        guard id.wholeMatch(of: /img_[0-9a-f]{64}/) != nil else { return nil }
        return images.appending(path: id)
    }

    /// Keeps a PNG or PDF, and returns the id the server will give it too.
    func store(image data: Data) -> String {
        let id = Self.imageID(for: data)
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        if let file = imageFile(id) { try? data.write(to: file, options: .atomic) }
        return id
    }

    func image(_ id: String) -> Data? {
        imageFile(id).flatMap { try? Data(contentsOf: $0) }
    }
}
