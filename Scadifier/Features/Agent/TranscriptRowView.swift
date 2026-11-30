import SwiftUI

/// One item of the conversation.
struct TranscriptRowView: View {
    let item: TranscriptItem
    let model: AgentModel
    @AppStorage(PreferenceKey.agentShowsDetails) private var showsDetails = false
    @State private var isExpanded: Bool?
    @State private var enlarged: String?

    var body: some View {
        content.font(ChatStyle.body)
    }

    @ViewBuilder private var content: some View {
        switch item.content {
        case .user(let text, let images, let documents):
            VStack(alignment: .trailing, spacing: 4) {
                ForEach(Array(documents.enumerated()), id: \.offset) { _, name in
                    Label(name, systemImage: "doc.richtext")
                        .font(ChatStyle.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if !images.isEmpty {
                    folded(images, title: images.count == 1 ? "1 image" : "\(images.count) images")
                }
                if !text.isEmpty {
                    Text(text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: ChatStyle.radius))
                }
            }
            .padding(.leading, 24)
            .frame(maxWidth: .infinity, alignment: .trailing)
        case .assistant(let text, let interrupted):
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.markdown(text))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if interrupted {
                    Label("Interrupted", systemImage: "exclamationmark.circle")
                        .font(ChatStyle.detail)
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
        case .markupRequest(let call, let images, let isAnswered):
            markupRequest(call, images: images, isAnswered: isAnswered)
        case .finish(let call, let unverified, let added, let removed):
            finish(call, unverified: unverified, added: added, removed: removed)
        case .usageLimit(let text):
            usageLimit(text)
        case .note(let text):
            Text(text)
                .font(ChatStyle.detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    /// The alert, with what can be done about it while it ends the conversation.
    private func usageLimit(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text(text).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
            }
            if model.canActOnUsageLimit(item.id) {
                Group {
                    if model.toppedUpNoteID == item.id {
                        Button("Send again") { model.sendAgain() }
                            .disabled(!model.canSend)
                    } else {
                        Button("Increase limit") { model.isIncreasingLimit = true }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .controlSize(.small)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: ChatStyle.radius))
        .overlay(RoundedRectangle(cornerRadius: ChatStyle.radius).strokeBorder(.red.opacity(0.45)))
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
                    Group {
                        if running {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: failed ? "xmark.circle" : "checkmark.circle")
                        }
                    }
                    .frame(width: 14)
                    Text(title).lineLimit(1)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                    Spacer(minLength: 4)
                    if !expanded {
                        ForEach(images, id: \.self) { id in
                            if let image = model.image(id) { thumbnail(image) }
                        }
                    }
                }
                .font(ChatStyle.detail)
                .foregroundStyle(failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                // Under the title, not under the symbol.
                Group {
                    pictures(images)
                    if !detail.isEmpty {
                        Text(String(detail.prefix(4000)))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .chatCard()
                    }
                }
                .padding(.leading, 19)
            }
        }
    }

    /// A render at a glance.
    private func thumbnail(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .padding(1)
            .frame(width: 40, height: 28)
            .background(.white, in: RoundedRectangle(cornerRadius: 5))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.15)))
            .accessibilityLabel("Picture of the model")
    }

    /// Pictures as wide as the panel, each opening larger still.
    @ViewBuilder private func pictures(_ ids: [String]) -> some View {
        ForEach(ids, id: \.self) { id in
            if let image = model.image(id) {
                Button {
                    enlarged = id
                } label: {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.12)))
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

    private func markupRequest(_ call: ToolUse, images: [String], isAnswered: Bool) -> some View {
        let isWaiting = !isAnswered && model.question?.id == call.id
        return VStack(alignment: .leading, spacing: 6) {
            Label(isWaiting ? "Draw on the model" : "Asked you to mark the model", systemImage: "pencil.tip")
                .font(ChatStyle.heading)
                .foregroundStyle(isWaiting ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            Text(call.input["message"]?.stringValue ?? "")
                .fixedSize(horizontal: false, vertical: true)
            if !images.isEmpty {
                folded(images, title: "Your markup")
            } else if isAnswered {
                Text("Not marked").font(ChatStyle.detail).foregroundStyle(.secondary)
            }
            if isWaiting {
                HStack {
                    Button("Skip") { model.skipMarkup() }
                    Spacer()
                    if model.viewer?.isMarkingUp != true {
                        Button("Turn On Pen") { model.startMarkup() }
                    }
                    Button("Send Markup") { model.sendMarkup() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.hasMarkup)
                }
                .controlSize(.small)
                .disabled(!model.canSend)
            }
        }
        .chatCard()
    }

    /// A row naming some pictures, with a glance at them; opening it shows them large.
    private func folded(_ images: [String], title: LocalizedStringKey) -> some View {
        let expanded = isExpanded ?? false
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                isExpanded = !expanded
            } label: {
                HStack(spacing: 5) {
                    Text(title)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                    Spacer(minLength: 4)
                    if !expanded {
                        ForEach(images, id: \.self) { id in
                            if let image = model.image(id) { thumbnail(image) }
                        }
                    }
                }
                .font(ChatStyle.detail)
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded { pictures(images) }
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
        .font(ChatStyle.detail)
        .chatCard()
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

    private func finish(_ call: ToolUse, unverified: Bool, added: Int, removed: Int) -> some View {
        let input = call.input
        func strings(_ key: String) -> [String] {
            input[key]?.arrayValue?.compactMap(\.stringValue) ?? []
        }
        func list(_ title: LocalizedStringKey, _ items: [String]) -> some View {
            Group {
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(ChatStyle.heading)
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text("•")
                                Text(item)
                            }
                        }
                    }
                }
            }
        }
        let requirements = input["requirements"]?.arrayValue ?? []
        let met = requirements.count { $0["met"]?.boolValue == true }
        let assumptions = strings("assumptions")
        let adjustable = strings("adjustable_parameters")
        let limitations = strings("limitations")
        let hasDetails = !requirements.isEmpty || !assumptions.isEmpty || !adjustable.isEmpty
        let expanded = isExpanded ?? showsDetails

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label(
                    unverified ? "Unverified" : "Done",
                    systemImage: unverified ? "exclamationmark.triangle.fill" : "checkmark.seal.fill"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(unverified ? Color.orange : Color.green)
                Spacer(minLength: 4)
                if added > 0 || removed > 0 {
                    HStack(spacing: 5) {
                        Text(verbatim: "+\(added)").foregroundStyle(.green)
                        Text(verbatim: "−\(removed)").foregroundStyle(.red)
                    }
                    .font(ChatStyle.detail.monospacedDigit())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(added) lines added, \(removed) removed")
                }
            }
            Text(Self.markdown(input["summary"]?.stringValue ?? ""))
                .textSelection(.enabled)
            // What was not done is never folded away.
            list("Limitations", limitations).font(ChatStyle.detail)

            if hasDetails {
                Button {
                    isExpanded = !expanded
                } label: {
                    HStack(spacing: 4) {
                        Text(
                            requirements.isEmpty ? "Details" : "Details · \(met) of \(requirements.count) met"
                        )
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .font(ChatStyle.detail)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if expanded, hasDetails {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(requirements.enumerated()), id: \.offset) { _, requirement in
                        let isMet = requirement["met"]?.boolValue == true
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: isMet ? "checkmark" : "xmark")
                                .foregroundStyle(isMet ? Color.green : Color.orange)
                                .accessibilityLabel(isMet ? "Met" : "Not met")
                            VStack(alignment: .leading, spacing: 1) {
                                let id = requirement["id"]?.stringValue ?? ""
                                Text(model.plan.first { $0.id == id }?.text ?? id)
                                Text(requirement["evidence"]?.stringValue ?? "").foregroundStyle(.secondary)
                            }
                        }
                    }
                    list("Assumptions", assumptions)
                    if !adjustable.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("You can adjust").font(ChatStyle.heading)
                            Text(adjustable.joined(separator: ", "))
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
                .font(ChatStyle.detail)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .chatCard()
    }
}
