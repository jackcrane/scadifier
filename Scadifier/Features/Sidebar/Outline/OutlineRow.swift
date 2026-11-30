import SwiftUI

/// A line of the outline. Clicking it jumps; the chevron opens it.
struct OutlineRow: View {
    let row: OutlineModel.Row
    let isCurrent: Bool
    /// Takes the name's place while it is being changed.
    var nameField: RenameField?
    /// How git has the file or folder, if it has changed.
    var status: GitSnapshot.Change.Kind?
    let jump: () -> Void
    let toggle: () -> Void

    @State private var isHovered = false
    private let theme = EditorTheme.scadifier

    private var item: OutlineItem { row.item }

    var body: some View {
        HStack(spacing: 2) {
            disclosure
            if let nameField {
                // Not inside the button, which would take the field's clicks.
                HStack(spacing: 5) {
                    icon
                        .frame(width: 15)
                    nameField
                }
            } else {
                label
            }
        }
        .padding(.leading, CGFloat(row.depth) * 12 + 2)
        .padding(.trailing, 4)
        .frame(height: 22)
        .background(background, in: RoundedRectangle(cornerRadius: 5))
        .onHover { isHovered = $0 }
        .help(item.detail.isEmpty ? item.name : "\(item.name)  \(item.detail)")
    }

    private var label: some View {
        Button(action: jump) {
            HStack(spacing: 5) {
                icon
                    .frame(width: 15)
                Text(item.name)
                    .font(.system(size: 12))
                    .strikethrough(item.modifiers.contains("*"))
                    .foregroundStyle(status?.color ?? .primary)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !item.modifiers.isEmpty {
                    Text(item.modifiers)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.color(for: .modifier).color)
                        .help(Self.meaning(of: item.modifiers))
                }
                Text(item.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                // A folder only takes the color of what is in it.
                if let status, item.kind == .document {
                    Text(status.letter)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(status.color)
                        .help(status.rawValue)
                }
            }
            .opacity(item.modifiers.contains("*") ? 0.5 : 1)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.kind.rawValue) \(item.name) \(item.detail)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var background: AnyShapeStyle {
        if isCurrent { return AnyShapeStyle(Color.accentColor.opacity(0.22)) }
        return AnyShapeStyle(.primary.opacity(isHovered ? 0.06 : 0))
    }

    @ViewBuilder private var disclosure: some View {
        if item.children.isEmpty {
            Color.clear.frame(width: 12, height: 1)
        } else {
            Button(action: toggle) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                    .frame(width: 12, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.isExpanded ? "Collapse \(item.name)" : "Expand \(item.name)")
        }
    }

    /// Declarations get the completion list's lettered badges; geometry gets its shape.
    @ViewBuilder private var icon: some View {
        switch item.kind {
        case .module: badge("M", .builtinModule)
        case .function: badge("F", .builtinFunction)
        case .variable: badge("V", .specialVariable)
        case .file:
            // `use` also takes fonts, which are not SCAD files.
            if item.name.lowercased().hasSuffix(".scad") {
                scadFile
            } else {
                symbol("doc.text", theme.color(for: .preprocessor).color)
            }
        case .folder: symbol("folder", .secondary)
        case .document: scadFile
        case .shape: symbol(Self.symbolName(forShape: item.name), .accentColor)
        case .control: symbol(Self.symbolName(forControl: item.name), theme.color(for: .keyword).color)
        case .section: EmptyView()
        }
    }

    private var scadFile: some View {
        SCADFileIcon(size: 14)
            .foregroundStyle(Color.accentColor)
    }

    private func badge(_ letter: String, _ kind: TokenKind) -> some View {
        Text(letter)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 13, height: 13)
            .background(theme.color(for: kind).color, in: .rect(cornerRadius: 3))
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 11))
            .foregroundStyle(color)
    }

    static func symbolName(forShape name: String) -> String {
        switch name {
        case "cube": "cube"
        case "sphere": "circle.circle"
        case "cylinder": "cylinder"
        case "polyhedron": "pyramid"
        case "square": "square"
        case "circle": "circle"
        case "polygon": "pentagon"
        case "text": "textformat"
        case "union": "square.on.square"
        case "difference": "square.on.square.dashed"
        case "intersection": "square.on.square.intersection.dashed"
        case "hull": "hexagon"
        case "minkowski": "circle.hexagongrid"
        case "translate": "arrow.up.and.down.and.arrow.left.and.right"
        case "rotate": "rotate.3d"
        case "scale", "resize": "arrow.up.left.and.arrow.down.right"
        case "mirror": "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case "color": "paintpalette"
        case "linear_extrude", "rotate_extrude": "square.stack.3d.up"
        case "import", "surface": "square.and.arrow.down"
        // A module of the user's own, or anything else.
        default: "shippingbox"
        }
    }

    static func symbolName(forControl name: String) -> String {
        switch name {
        case "for", "intersection_for": "repeat"
        case "if", "else": "arrow.triangle.branch"
        case "group": "curlybraces"
        default: "equal.square"
        }
    }

    private static func meaning(of modifiers: String) -> String {
        let meanings: [Character: String] = [
            "*": "* disabled", "!": "! shown alone", "#": "# highlighted", "%": "% background",
        ]
        return modifiers.compactMap { meanings[$0] }.joined(separator: ", ")
    }
}
