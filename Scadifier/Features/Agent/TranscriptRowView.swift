import SwiftUI

/// One item of the conversation.
struct TranscriptRowView: View {
    let item: TranscriptItem
    let model: AgentModel
    var isLast = false
    @AppStorage(PreferenceKey.agentShowsDetails) private var showsDetails = false
    @State private var isExpanded: Bool?
    @State private var enlarged: String?

    var body: some View {
        switch item.content {
        case .user(let text, let images):
            VStack(alignment: .trailing, spacing: 4) {
                thumbnails(images)
                if !text.isEmpty {
                    Text(text)
                        .textSelection(.enabled)
                        .padding(8)
                        .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        case .assistant(let text, let interrupted):
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.markdown(text))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if interrupted {
                    Label("Interrupted", systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .tool(_, let title, let detail, let images, let failed, let running):
            tool(title: title, detail: detail, images: images, failed: failed, running: running)
        case .question(let call, let answer):
            if answer == nil, model.question?.id == call.id {
                QuestionCardView(call: call) { model.answer($0) }
                    .disabled(!model.canSend)
            } else {
                answered(call, answer: answer)
            }
        case .finish(let call, let unverified):
            finish(call, unverified: unverified)
        case .note(let text):
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    private func tool(title: String, detail: String, images: [String], failed: Bool, running: Bool)
        -> some View
    {
        let expanded = isExpanded ?? showsDetails
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                isExpanded = !expanded
            } label: {
                HStack(spacing: 5) {
                    if running {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: failed ? "xmark.circle" : "checkmark.circle")
                    }
                    Text(title).lineLimit(1)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").imageScale(.small)
                    Spacer(minLength: 0)
                }
                .font(.caption)
                .foregroundStyle(failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            thumbnails(images)
            if expanded, !detail.isEmpty {
                Text(String(detail.prefix(4000)))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    @ViewBuilder private func thumbnails(_ ids: [String]) -> some View {
        ForEach(ids, id: \.self) { id in
            if let image = model.image(id) {
                Button {
                    enlarged = id
                } label: {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 140)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Picture of the model. Opens larger.")
                .popover(
                    isPresented: Binding(get: { enlarged == id }, set: { if !$0 { enlarged = nil } })
                ) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 640, height: 640)
                        .padding(8)
                }
            }
        }
    }

    private func answered(_ call: ToolUse, answer: String?) -> some View {
        let parsed = answer.flatMap { try? JSONValue.parse(Data($0.utf8)) }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(Array((call.input["questions"]?.arrayValue ?? []).enumerated()), id: \.offset) {
                _,
                question in
                let given = parsed?["answers"]?[question["id"]?.stringValue ?? ""]
                Text(question["question"]?.stringValue ?? "").foregroundStyle(.secondary)
                if let given {
                    Text(Self.describe(given)).fontWeight(.medium)
                }
            }
            if parsed == nil, let answer { Text(answer).foregroundStyle(.secondary) }
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    static func describe(_ answer: JSONValue) -> String {
        switch answer["source"]?.stringValue {
        case "delegated": return String(localized: "You decide")
        case "skipped": return String(localized: "Skipped")
        default: break
        }
        guard let value = answer["value"] else { return "" }
        if let values = value.arrayValue { return values.compactMap(\.stringValue).joined(separator: ", ") }
        return value.stringValue ?? value.text
    }

    private func finish(_ call: ToolUse, unverified: Bool) -> some View {
        let input = call.input
        func list(_ title: LocalizedStringKey, _ key: String) -> some View {
            let items = input[key]?.arrayValue?.compactMap(\.stringValue) ?? []
            return Group {
                if !items.isEmpty {
                    Text(title).font(.caption.weight(.semibold))
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Text("• \(item)").font(.caption)
                    }
                }
            }
        }
        return VStack(alignment: .leading, spacing: 5) {
            Label(
                unverified ? "Unverified" : "Done",
                systemImage: unverified ? "exclamationmark.triangle.fill" : "checkmark.seal.fill"
            )
            .font(.callout.weight(.semibold))
            .foregroundStyle(unverified ? Color.orange : Color.green)
            Text(input["summary"]?.stringValue ?? "")
            ForEach(Array((input["requirements"]?.arrayValue ?? []).enumerated()), id: \.offset) {
                _,
                requirement in
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    let met = requirement["met"]?.boolValue == true
                    Image(systemName: met ? "checkmark" : "xmark")
                        .accessibilityLabel(met ? "Met" : "Not met")
                    VStack(alignment: .leading) {
                        let id = requirement["id"]?.stringValue ?? ""
                        Text(model.plan.first { $0.id == id }?.text ?? id)
                        Text(requirement["evidence"]?.stringValue ?? "").foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }
            list("Assumptions", "assumptions")
            list("You can adjust", "adjustable_parameters")
            list("Limitations", "limitations")
            if isLast, model.canUndoRun {
                Button("Undo Run") { model.undoRun() }
                    .controlSize(.small)
                    .help("Put the code back as it was before the last run")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }
}
