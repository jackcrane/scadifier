import SwiftUI
import UniformTypeIdentifiers

/// Where the next message is written.
struct ComposerView: View {
    @Bindable var model: AgentModel
    @State private var isChoosingImage = false
    @FocusState private var isFocused: Bool

    var body: some View {
        box
            .disabled(model.runningElsewhere != nil || (model.isRunning && !model.isShowingRunningThread))
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.hasMarkup {
                HStack {
                    Label("Your markup will be sent", systemImage: "pencil.tip")
                    Spacer()
                    Button("Remove Markup", systemImage: "xmark.circle.fill") { model.clearMarkup() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                }
                .font(ChatStyle.detail)
                .foregroundStyle(.secondary)
            }
            if !model.attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(model.attachments) { attachment in
                            if let image = NSImage(data: attachment.data) {
                                Button {
                                    model.attachments.removeAll { $0.id == attachment.id }
                                } label: {
                                    Image(nsImage: image).resizable().scaledToFit().frame(height: 44)
                                }
                                .buttonStyle(.plain)
                                .help("Remove")
                                .accessibilityLabel("Attached image. Removes it.")
                            }
                        }
                    }
                }
            }
            TextEditor(text: $model.draft)
                .font(.body)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 36, maxHeight: 100)
                .fixedSize(horizontal: false, vertical: true)
                .focused($isFocused)
                .accessibilityLabel("Message")
                .overlay(alignment: .topLeading) {
                    if model.draft.isEmpty {
                        Text("Describe a part or a change")
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                // Shift-Return starts a new line.
                .onKeyPress(.return, phases: .down) { press in
                    guard !press.modifiers.contains(.shift) else { return .ignored }
                    model.send()
                    return .handled
                }
            HStack(spacing: 8) {
                Button("Attach Image", systemImage: "paperclip") { isChoosingImage = true }
                    .labelStyle(.iconOnly)
                    .buttonStyle(GhostButtonStyle())
                    .help("Attach an image")
                picker
                Spacer()
                if model.isRunning {
                    Button("Stop", systemImage: "stop.circle.fill") { model.stop() }
                        .font(.system(size: 26))
                        .keyboardShortcut(".")
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill") { model.send() }
                        .font(.system(size: 26))
                        .disabled(
                            !model.canSend || (!model.hasMarkup && model.draft.allSatisfy(\.isWhitespace))
                        )
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .padding(8)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach(attach)
            return !urls.isEmpty
        }
        .fileImporter(isPresented: $isChoosingImage, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { attach(url) }
        }
    }

    /// A menu rather than a picker, which cannot be colored to match the paperclip.
    private var picker: some View {
        Menu {
            Picker("Model", selection: Binding(get: { model.modelID }, set: { model.chooseModel($0) })) {
                Section("Model") {
                    ForEach(model.models) { info in
                        Text(info.name).tag(info.id)
                    }
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 3) {
                Text(model.model?.name ?? "")
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Model")
        .accessibilityValue(model.model?.name ?? "")
    }

    private func attach(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url) { model.attach(data) }
    }
}
