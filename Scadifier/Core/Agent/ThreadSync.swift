import Foundation

/// Brings the Mac's copy of a conversation and the server's together. Messages are
/// only ever added, so sending what the server lacks is all an outbox needs to do.
struct ThreadSync {
    let client: AgentClient
    let cache: ThreadCache

    /// Makes the thread on the server, if it is not there. Safe to repeat.
    func create(_ thread: inout LocalThread) async throws {
        guard !thread.isOnServer else { return }
        var body: [String: JSONValue] = [
            "id": .string(thread.summary.id), "model": .string(thread.summary.model),
            "thinking_level": .string(thread.summary.thinkingLevel),
        ]
        body["project_ref"] = thread.summary.fileID.map { ["file_id": .string($0)] }
        _ = try await client.json("POST", "threads", body: .object(body))
        thread.isOnServer = true
    }

    /// Sends what the server does not have yet: the thread, pictures, then messages.
    func push(_ thread: inout LocalThread, runID: String?) async throws {
        let id = thread.summary.id
        try await create(&thread)
        let pending = thread.messages.filter { $0.seq == nil }
        guard !pending.isEmpty else { return }

        // A picture goes up before the message that refers to it.
        for image in pending.flatMap({ ContentBlock.fileIDs(in: $0.content) })
        where !thread.uploadedImages.contains(image) {
            guard let data = cache.image(image) else { continue }
            try await client.send(
                "POST",
                "threads/\(id)/images",
                raw: data,
                headers: ["Content-Type": AttachedDocument.isPDF(data) ? "application/pdf" : "image/png"]
            )
            thread.uploadedImages.insert(image)
        }

        for start in stride(from: 0, to: pending.count, by: 100) {
            let batch = Array(pending[start..<min(start + 100, pending.count)])
            var body: [String: JSONValue] = [
                "expected_last_seq": .int(thread.lastSeq), "messages": .array(batch.map(\.wire)),
            ]
            body["run_id"] = runID.map(JSONValue.string)
            let answer: JSONValue
            do {
                answer = try await client.json("POST", "threads/\(id)/messages", body: .object(body))
            } catch AgentClient.Failure.conflict("stale_sequence", let conflict) {
                // Another Mac added messages. Take them, then send ours after.
                merge(conflict["error"]?["messages"]?.arrayValue ?? [], into: &thread)
                body["expected_last_seq"] = .int(thread.lastSeq)
                answer = try await client.json("POST", "threads/\(id)/messages", body: .object(body))
            }
            for entry in answer["messages"]?.arrayValue ?? [] {
                if let index = thread.messages.firstIndex(where: {
                    $0.id == entry["client_msg_id"]?.stringValue
                }) {
                    thread.messages[index].seq = entry["seq"]?.intValue
                }
            }
            cache.save(thread)
        }
    }

    /// Takes what the server has that this Mac does not.
    func pull(_ thread: inout LocalThread) async throws {
        var hasMore = true
        while hasMore {
            let page = try await client.json(
                "GET",
                "threads/\(thread.summary.id)",
                query: [URLQueryItem(name: "after_seq", value: String(thread.lastSeq))]
            )
            if var summary = page["thread"].flatMap(ThreadSummary.init) {
                // The server may not have been told, as with older conversations.
                summary.fileID = summary.fileID ?? thread.summary.fileID
                thread.summary = summary
            }
            let messages = page["messages"]?.arrayValue ?? []
            merge(messages, into: &thread)
            thread.isOnServer = true
            hasMore = page["has_more"]?.boolValue == true && !messages.isEmpty
        }
        cache.save(thread)
        try await fetchImages(of: thread)
    }

    func fetchImages(of thread: LocalThread) async throws {
        for image in thread.messages.flatMap({ ContentBlock.fileIDs(in: $0.content) })
        where cache.image(image) == nil {
            let data = try await client.send("GET", "threads/\(thread.summary.id)/images/\(image)")
            _ = cache.store(image: data)
        }
    }

    private func merge(_ wire: [JSONValue], into thread: inout LocalThread) {
        for message in wire.compactMap(AgentMessage.init(wire:)) {
            if let index = thread.messages.firstIndex(where: { $0.id == message.id }) {
                thread.messages[index].seq = message.seq
            } else {
                thread.messages.append(message)
            }
            thread.uploadedImages.formUnion(ContentBlock.fileIDs(in: message.content))
        }
        // Stored order first; what is still to be sent stays at the end.
        thread.messages = thread.messages.enumerated().sorted { a, b in
            (a.element.seq ?? .max, a.offset) < (b.element.seq ?? .max, b.offset)
        }.map(\.element)
    }
}
