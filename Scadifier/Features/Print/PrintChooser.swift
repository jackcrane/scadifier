import SwiftUI

/// The first question on printing: a 3D print of the part, or a drawing of it.
struct PrintChooser: View {
    /// The part's name, for the heading.
    let part: String
    /// Whether to start on the 3D print, as the command for Bambu Studio does.
    var startsPrinting = false
    let print3D: () async throws -> Void
    /// `true` to go on to the drawing, `false` to close.
    let finish: (Bool) -> Void

    private let application = BambuStudio.application
    @State private var task: Task<Void, Never>?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Print “\(part)”")
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 10) {
                PrintChoice(
                    title: "3D Print",
                    detail: application == nil ? "Bambu Studio is not installed" : "Open in Bambu Studio",
                    isBusy: task != nil,
                    action: start
                ) {
                    if let application {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: application.path))
                            .resizable()
                    } else {
                        symbol("cube")
                    }
                }
                .disabled(application == nil || task != nil)
                PrintChoice(title: "Drawing", detail: "Paper or PDF") {
                    finish(true)
                } icon: {
                    symbol("printer")
                }
                .disabled(task != nil)
            }
            HStack(alignment: .firstTextBaseline) {
                if let failure {
                    Text(failure)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .help(failure)
                }
                Spacer()
                Button("Cancel") {
                    task?.cancel()
                    finish(false)
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        // One size, as the sheet does not resize.
        .frame(width: 380, height: 240)
        .onAppear { if startsPrinting { start() } }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .padding(4)
            .foregroundStyle(.tint)
    }

    private func start() {
        failure = nil
        task = Task {
            do {
                try await print3D()
                finish(false)
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
                task = nil
            }
        }
    }
}

/// One way to print, as a tile with its picture.
private struct PrintChoice<Icon: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var isBusy = false
    let action: () -> Void
    @ViewBuilder let icon: Icon

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        let isLit = isHovered && isEnabled
        let shape = RoundedRectangle(cornerRadius: 10)
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    if isBusy {
                        ProgressView()
                    } else {
                        icon
                    }
                }
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.top, 4)
                Text(isBusy ? "Preparing the model…" : detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.primary.opacity(isLit ? 0.09 : 0.045), in: shape)
            .overlay {
                shape.strokeBorder(.tint, lineWidth: 1.5)
                    .opacity(isLit ? 1 : 0)
            }
            .contentShape(shape)
            .opacity(isEnabled || isBusy ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
