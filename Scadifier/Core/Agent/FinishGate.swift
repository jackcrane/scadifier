import Foundation

/// What has been checked, and of which revision of the project.
nonisolated struct Verification: Sendable, Equatable {
    var compiledRevision: Int?
    var compileErrors: [String] = []
    var renderedRevision: Int?
}

nonisolated struct PlanItem: Sendable, Equatable, Identifiable {
    var id: String
    var kind: String
    var text: String
    var status: String
    var check: String?

    var isRequirement: Bool { kind == "requirement" }

    static func items(from input: JSONValue) -> [PlanItem] {
        (input["items"]?.arrayValue ?? []).compactMap { item in
            guard let id = item["id"]?.stringValue, let text = item["text"]?.stringValue else { return nil }
            return PlanItem(
                id: id,
                kind: item["kind"]?.stringValue ?? "step",
                text: text,
                status: item["status"]?.stringValue ?? "pending",
                check: item["check"]?.stringValue
            )
        }
    }
}

/// Decides whether `finish_task` may be accepted. The harness enforces this, so the
/// model cannot talk its way past it.
nonisolated enum FinishGate {
    /// After this many refusals the result is accepted, marked unverified.
    static let patience = 3

    /// Why the work is not finished; empty if it is.
    static func problems(
        _ input: JSONValue,
        revision: Int,
        verification: Verification,
        plan: [PlanItem]
    ) -> [String] {
        var problems: [String] = []
        if verification.compiledRevision != revision {
            problems.append(
                "The file changed after the last compile, or was never compiled. "
                    + "Call compile_model at the current revision."
            )
        } else if !verification.compileErrors.isEmpty {
            problems.append(
                "The last compile has errors: " + verification.compileErrors.prefix(3).joined(separator: "; ")
            )
        }
        if verification.renderedRevision != revision {
            problems.append("No render_views succeeded at the current revision. Render and look.")
        }

        let reported = input["requirements"]?.arrayValue ?? []
        let limitations = input["limitations"]?.arrayValue ?? []
        let required = plan.filter { $0.isRequirement && $0.status != "dropped" }.map(\.id)
        let covered = Set(reported.compactMap { $0["id"]?.stringValue })
        let missing = required.filter { !covered.contains($0) }
        if !missing.isEmpty {
            problems.append("`requirements` does not cover: \(missing.joined(separator: ", ")).")
        }
        if reported.contains(where: { $0["met"]?.boolValue != true }), limitations.isEmpty {
            problems.append("A requirement is not met, but `limitations` does not explain it.")
        }
        return problems
    }
}
