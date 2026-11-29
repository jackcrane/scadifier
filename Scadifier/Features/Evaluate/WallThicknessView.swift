import SwiftUI

/// What a wall thickness window is opened with.
nonisolated struct WallThicknessRequest: Codable, Hashable {
    /// Tells one analysis from another, so each gets its own window.
    var id = UUID()
    /// The program as it was when the analysis was asked for.
    var source: String
}

/// Content of a wall thickness analysis window: the model in thickness colors and the section tools.
struct WallThicknessView: View {
    let source: String
    @State private var model = WallThicknessModel()
    private let theme = ViewerTheme.scadifier

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                theme.background.color
                content
            }
            if model.grid != nil {
                Divider()
                controls
            }
        }
        .frame(minWidth: 600, minHeight: 400)
        .navigationTitle("Check Wall Thickness")
        .task { await model.run(source: source) }
        // For the Viewport menu's shortcuts, once there is something to look at.
        .focusedSceneValue(\.viewport, model.grid == nil ? nil : model.view)
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .rendering:
            // OpenSCAD does not say how far along it is.
            loading("Rendering model…")
        case .preparing:
            loading("Preparing model…")
        case .measuring(let done):
            loading("Measuring walls…", done: done)
        case .failed(let reason):
            Text(reason)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .padding()
        case .finished(let grid):
            if let view = model.view {
                ModelViewHost(view: view)
                    .overlay(alignment: .topTrailing) { viewControls(view) }
                    .overlay(alignment: .bottomLeading) { legend(grid) }
                    .overlay(alignment: .topLeading) { readout }
            } else {
                Text("This Mac cannot draw 3D previews.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A spinner over the stage's name and, once it can be told, how far along it is.
    private func loading(_ stage: LocalizedStringKey, done: Double? = nil) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
            Text(stage)
                .font(.title2)
                .foregroundStyle(.secondary)
            // Holds its place when hidden, so nothing moves between stages.
            VStack(spacing: 6) {
                ProgressView(value: done ?? 0)
                    .progressViewStyle(.linear)
                Text(done ?? 0, format: .percent.precision(.fractionLength(0)))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 220)
            .opacity(done == nil ? 0 : 1)
        }
    }

    private func viewControls(_ view: ModelView) -> some View {
        HStack(spacing: 8) {
            Button("Zoom to Fit") { view.fit() }
                .help("Zoom to Fit (⌘0)")
            Menu("View") {
                ForEach(OrbitCamera.Preset.allCases) { preset in
                    Button(preset.rawValue) { view.look(preset) }
                }
            }
            .fixedSize()
        }
        .padding(12)
    }

    /// The thickness under the pointer, beside it.
    @ViewBuilder private var readout: some View {
        if let readout = model.readout {
            Group {
                if let thickness = readout.thickness {
                    Text(verbatim: Self.number(thickness))
                } else {
                    Text("Too thin to measure")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
            .fixedSize()
            .offset(x: readout.location.x + 14, y: readout.location.y + 14)
            .allowsHitTesting(false)
        }
    }

    private func legend(_ grid: ThicknessGrid) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Wall thickness")
            LinearGradient(
                colors: ThicknessColors.stops.map { rgb in
                    Color(.sRGB, red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
                },
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 8)
            HStack {
                Text(verbatim: "0")
                Spacer()
                Text(Self.number(grid.maximumThickness))
            }
            .monospacedDigit()
            Text("Cube size \(Self.number(grid.cellSize))")
                .foregroundStyle(.secondary)
                .help("Walls thinner than a cube can be missed.")
        }
        .font(.system(size: 11))
        .frame(width: 160)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(6)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Toggle("Section View", isOn: $model.isSectioned)
            Group {
                Picker(
                    "Axis",
                    selection: Binding(get: { model.cut.axis }, set: { model.cut(along: $0) })
                ) {
                    ForEach(SectionCut.Axis.allCases) { axis in
                        Text(verbatim: axis.title).tag(axis)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Slider(value: $model.cut.position, in: model.cutRange) {
                    Text("Position")
                }
                .labelsHidden()
                Text(verbatim: "\(model.cut.axis.title) = \(Self.number(model.cut.position))")
                    .monospacedDigit()
                    .frame(width: 80, alignment: .leading)
                Toggle("Flip", isOn: $model.cut.isFlipped)
                    .disabled(model.cut.isSliceOnly)
                Toggle("Slice Only", isOn: $model.cut.isSliceOnly)
            }
            .disabled(!model.isSectioned)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private static func number(_ value: Float) -> String {
        Double(value).formatted(.number.precision(.fractionLength(0...3)))
    }
}

/// One window per analysis.
struct WallThicknessWindow: Scene {
    static let id = "wall-thickness"

    var body: some Scene {
        WindowGroup("Check Wall Thickness", id: Self.id, for: WallThicknessRequest.self) { $request in
            if let request {
                WallThicknessView(source: request.source)
                    .appliesAppAppearance()
            }
        }
        .defaultSize(width: 800, height: 600)
        // Only the Evaluate menu opens these, not File > New or a relaunch.
        .commandsRemoved()
        .restorationBehavior(.disabled)
    }
}

#Preview {
    WallThicknessView(source: "difference() { cube(20); translate([2, 2, 2]) cube(16); }")
}
