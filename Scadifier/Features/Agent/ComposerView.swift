import SwiftUI
import UniformTypeIdentifiers

/// Where the next message is written.
struct ComposerView: View {
    @Bindable var model: AgentModel
    @State private var isChoosingImage = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
                Toggle("Include selection", isOn: $model.includesSelection)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .labelStyle(.titleOnly)
                    .help("Send the selected code with the message")
                Spacer()
                if model.isRunning {
                    Button("Stop", systemImage: "stop.circle.fill") { model.stop() }
                        .keyboardShortcut(".")
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill") { model.send() }
                        .disabled(!model.canSend || model.draft.allSatisfy(\.isWhitespace))
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .imageScale(.large)
        }
        .padding(8)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .disabled(model.runningElsewhere != nil || (model.isRunning && !model.isShowingRunningThread))
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach(attach)
            return !urls.isEmpty
        }
        .fileImporter(isPresented: $isChoosingImage, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { attach(url) }
        }
    }

    private func attach(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url) { model.attach(data) }
    }
}
