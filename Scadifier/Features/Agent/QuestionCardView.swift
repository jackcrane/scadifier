import SwiftUI

/// The assistant's questions, answered in place. The run waits meanwhile.
struct QuestionCardView: View {
    let call: ToolUse
    let submit: (JSONValue) -> Void

    private struct Answer {
        var chosen: Set<String> = []
        var text = ""
        var isDelegated = false
    }

    @State private var answers: [String: Answer] = [:]

    private var questions: [JSONValue] { call.input["questions"]?.arrayValue ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Waiting for your answer", systemImage: "questionmark.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tint)
            if let context = call.input["context"]?.stringValue {
                Text(context).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(questions.indices, id: \.self) { index in
                question(questions[index])
            }
            HStack {
                Button("Skip") {
                    answers = [:]
                    send()
                }
                Spacer()
                Button("Submit") { send() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func question(_ value: JSONValue) -> some View {
        let id = value["id"]?.stringValue ?? ""
        let kind = value["kind"]?.stringValue ?? "text"
        let options = value["options"]?.arrayValue ?? []
        let binding = Binding(
            get: { answers[id] ?? Answer() },
            set: { answers[id] = $0 }
        )
        VStack(alignment: .leading, spacing: 5) {
            if let header = value["header"]?.stringValue {
                Text(header)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.tint.opacity(0.15), in: Capsule())
            }
            Text(value["question"]?.stringValue ?? "")
                .fixedSize(horizontal: false, vertical: true)
            ForEach(options.indices, id: \.self) { index in
                let label = options[index]["label"]?.stringValue ?? ""
                let isChosen = binding.wrappedValue.chosen.contains(label)
                Button {
                    var answer = binding.wrappedValue
                    if kind == "multi_choice" {
                        answer.chosen.formSymmetricDifference([label])
                    } else {
                        answer.chosen = [label]
                        answer.text = ""
                    }
                    answer.isDelegated = false
                    binding.wrappedValue = answer
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: isChosen ? "largecircle.fill.circle" : "circle")
                        VStack(alignment: .leading) {
                            Text(label)
                            if let description = options[index]["description"]?.stringValue {
                                Text(description).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
            if options.isEmpty || value["allow_other"]?.boolValue != false {
                HStack {
                    TextField(
                        options.isEmpty ? "Answer" : "Other…",
                        text: Binding(
                            get: { binding.wrappedValue.text },
                            set: { text in
                                var answer = binding.wrappedValue
                                answer.text = text
                                if !text.isEmpty {
                                    answer.isDelegated = false
                                    if kind != "multi_choice" { answer.chosen = [] }
                                }
                                binding.wrappedValue = answer
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    if let unit = value["unit"]?.stringValue {
                        Text(unit).foregroundStyle(.secondary)
                    }
                }
            }
            Toggle(
                "You decide",
                isOn: Binding(
                    get: { binding.wrappedValue.isDelegated },
                    set: { binding.wrappedValue = $0 ? Answer(isDelegated: true) : Answer() }
                )
            )
            .toggleStyle(.checkbox)
            .font(.caption)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(value["question"]?.stringValue ?? "")
    }

    private func send() {
        var result: [String: JSONValue] = [:]
        for question in questions {
            let id = question["id"]?.stringValue ?? ""
            let answer = answers[id] ?? Answer()
            let kind = question["kind"]?.stringValue ?? "text"
            var value = JSONValue.null
            var source = "skipped"
            if answer.isDelegated {
                source = "delegated"
            } else if kind == "multi_choice", !answer.chosen.isEmpty || !answer.text.isEmpty {
                let all = answer.chosen.sorted() + (answer.text.isEmpty ? [] : [answer.text])
                value = .array(all.map(JSONValue.string))
                source = answer.text.isEmpty ? "option" : "other"
            } else if let chosen = answer.chosen.first {
                value = .string(chosen)
                source = "option"
            } else if !answer.text.isEmpty {
                if kind == "number", let number = Double(answer.text.replacing(",", with: ".")) {
                    value = .double(number)
                    source = "number"
                } else {
                    value = .string(answer.text)
                    source = question["options"] == nil ? "text" : "other"
                }
            }
            result[id] = ["value": value, "source": .string(source)]
        }
        submit(.object(result))
    }
}
