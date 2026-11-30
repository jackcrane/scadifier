import SwiftUI

/// A heading of the Git panel that folds away what is under it.
struct GitPanelHeader<Actions: View>: View {
    let title: LocalizedStringKey
    @Binding var isExpanded: Bool
    var count: Int?
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 4) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 10)
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            actions
                .buttonStyle(.borderless)
            if let count {
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.accentColor, in: Capsule())
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .frame(height: 22)
    }
}
