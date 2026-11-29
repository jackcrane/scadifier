import SwiftUI
import UniformTypeIdentifiers

/// Attaches pictures and PDFs dropped anywhere on the assistant's side of the window.
struct AttachmentDrop: ViewModifier {
    let model: AgentModel
    let isActive: Bool
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            // No types while another tab shows, without rebuilding the sidebar.
            .onDrop(of: isActive ? [.fileURL, .image, .pdf] : [], isTargeted: $isTargeted) { providers in
                providers.forEach(take)
                return !providers.isEmpty
            }
            .overlay {
                if isActive, isTargeted {
                    Label("Drop to attach", systemImage: "paperclip")
                        .font(.headline)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.regularMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: ChatStyle.radius)
                                .strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [6]))
                                .padding(6)
                        )
                        .allowsHitTesting(false)
                }
            }
    }

    /// A file is read from where it is; a picture dragged out of an app comes as data.
    private func take(_ provider: NSItemProvider) {
        let model = model
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in model.attach(contentsOf: url) }
            }
            return
        }
        guard
            let type = [UTType.pdf, .image].first(where: {
                provider.hasItemConformingToTypeIdentifier($0.identifier)
            })
        else { return }
        let name = provider.suggestedName ?? (type == .pdf ? "document.pdf" : "image")
        _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
            guard let data else { return }
            Task { @MainActor in model.attach(data, named: name) }
        }
    }
}
