import Foundation

/// The spans of one run, in OTLP's JSON form. They go to the API's relay, never to
/// a collector directly, and say what happened without any of the content.
final class AgentTrace {
    struct Span {
        var name: String
        var id = AgentTrace.random(bytes: 8)
        var parentID: String?
        var isClient = false
        var start = Date.now
        var end: Date?
        var attributes: [String: JSONValue] = [:]
        var failed = false
        /// Another trace this one carries on from, as "traceID-spanID".
        var link: String?
    }

    let traceID = AgentTrace.random(bytes: 16)
    /// The run itself, which the rest belong to.
    private(set) var root: Span
    private var finished: [Span] = []

    init(link: String? = nil) {
        root = Span(name: "invoke_agent scadifier-modeler", link: link)
        root.attributes["gen_ai.agent.name"] = "scadifier-modeler"
    }

    /// What a later run links to.
    var reference: String { "\(traceID)-\(root.id)" }

    static func random(bytes: Int) -> String {
        (0..<bytes).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    func span(_ name: String, parent: Span? = nil, isClient: Bool = false) -> Span {
        Span(name: name, parentID: (parent ?? root).id, isClient: isClient)
    }

    func end(_ span: Span) {
        var span = span
        span.end = span.end ?? .now
        finished.append(span)
    }

    /// The W3C header that lets the server carry the trace on.
    func traceparent(_ span: Span) -> String { "00-\(traceID)-\(span.id)-01" }

    func set(_ key: String, _ value: JSONValue) {
        root.attributes[key] = value
    }

    func endRoot() {
        end(root)
    }

    /// What has ended since the last call, ready to send; `nil` if nothing has.
    func export() -> JSONValue? {
        guard !finished.isEmpty else { return nil }
        let spans = finished.map(encode)
        finished = []
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        func attribute(_ key: String, _ value: String) -> JSONValue {
            ["key": .string(key), "value": ["stringValue": .string(value)]]
        }
        return [
            "resourceSpans": [
                [
                    "resource": [
                        "attributes": [
                            attribute("service.version", version),
                            attribute("os.version", ProcessInfo.processInfo.operatingSystemVersionString),
                            attribute("scadifier.device.id", AgentDevice.id),
                        ]
                    ],
                    "scopeSpans": [["spans": .array(spans)]],
                ]
            ]
        ]
    }

    private func encode(_ span: Span) -> JSONValue {
        func nanos(_ date: Date) -> JSONValue {
            .string(String(Int64(date.timeIntervalSince1970 * 1_000_000) * 1000))
        }
        func typed(_ value: JSONValue) -> JSONValue {
            switch value {
            case .bool(let value): ["boolValue": .bool(value)]
            case .int(let value): ["intValue": .string(String(value))]
            case .double(let value): ["doubleValue": .double(value)]
            case .string(let value): ["stringValue": .string(value)]
            default: ["stringValue": .string(value.text)]
            }
        }
        // Everything in a run can be grouped by the run's model.
        var attributes = span.attributes
        attributes["gen_ai.request.model"] =
            attributes["gen_ai.request.model"] ?? root.attributes["gen_ai.request.model"]
        var result: [String: JSONValue] = [
            "traceId": .string(traceID), "spanId": .string(span.id), "name": .string(span.name),
            "kind": .int(span.isClient ? 3 : 1), "startTimeUnixNano": nanos(span.start),
            "endTimeUnixNano": nanos(span.end ?? .now),
            "attributes": .array(
                attributes.sorted { $0.key < $1.key }.map {
                    ["key": .string($0.key), "value": typed($0.value)]
                }
            ),
        ]
        result["parentSpanId"] = span.parentID.map(JSONValue.string)
        if span.failed { result["status"] = ["code": 2] }
        if let parts = span.link?.split(separator: "-"), parts.count == 2 {
            result["links"] = [["traceId": .string(String(parts[0])), "spanId": .string(String(parts[1]))]]
        }
        return .object(result)
    }
}
