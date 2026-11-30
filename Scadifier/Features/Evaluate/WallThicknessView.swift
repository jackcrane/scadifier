import SwiftUI

/// What a wall thickness window is opened with.
nonisolated struct WallThicknessRequest: Codable, Hashable {
    /// Tells one analysis from another, so each gets its own window.
    var id = UUID()
    /// The program as it was when the analysis was asked for.
    var source: String
    /// Where relative paths in the source start.
    var directory: URL?
}

/// Content of a wall thickness analysis window: the model in thickness colors and the section tools.
struct WallThicknessView: View {
    let source: String
    var directory: URL?
    @State private var model = WallThicknessModel()
    @State private var showsDetails = false
    @State private var isOverControls = false
    /// Whether the account subscribes; `nil` until the server has said.
    @State private var isSubscribed: Bool?
    /// Why the server could not be asked.
    @State private var subscriptionFailure: String?
    /// Changing this asks the server again.
    @State private var subscriptionAttempt = 0
    private let theme = ViewerTheme.scadifier
    private let account = AccountModel.shared

    var body: some View {
        ZStack {
            theme.background.color
            if !account.isLoggedIn {
                SignInPrompt(icon: "ruler", message: "Log in to check wall thickness.")
            } else if isSubscribed == true {
                content
            } else if isSubscribed == false {
                SubscribePrompt(icon: "ruler", message: "Subscribe to check wall thickness.") {
                    subscriptionAttempt += 1
                }
            } else if let subscriptionFailure {
                ContentUnavailableView {
                    Label("Can't check your subscription", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(subscriptionFailure)
                } actions: {
                    Button("Try Again") { subscriptionAttempt += 1 }
                }
            } else {
                ProgressView()
            }
        }
        .frame(minWidth: 600, minHeight: 400)
        .navigationTitle("Check Wall Thickness")
        // Another account has a subscription of its own.
        .onChange(of: account.userID) { isSubscribed = nil }
        .task(id: [account.userID, String(subscriptionAttempt)]) {
            await loadSubscription()
        }
        // Only for a subscriber, so that subscribing starts the check.
        .task(id: isSubscribed) {
            guard isSubscribed == true else { return }
            await model.run(source: source, directory: directory)
        }
        // For the Viewport menu's shortcuts, once there is something to look at.
        .focusedSceneValue(\.viewport, isSubscribed != true || model.grid == nil ? nil : model.view)
    }

    /// Asks the server. A top-up balance alone does not open the evaluation tools.
    private func loadSubscription() async {
        subscriptionFailure = nil
        guard account.isLoggedIn, let server = AccountPage.url else {
            isSubscribed = nil
            return
        }
        let account = account
        let client = AgentClient(server: server) { fresh in
            await account.accessToken(forceRefresh: fresh)
        }
        do {
            isSubscribed = try await client.usage().isSubscribed
        } catch {
            if !Task.isCancelled { subscriptionFailure = error.localizedDescription }
        }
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
                    // The legend rides on the bar, which lies over the view.
                    .overlay(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 0) {
                            legend(grid)
                            controls
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .modifier(FrostedGlass(Rectangle()))
                                .overlay(alignment: .top) { Divider() }
                                .onHover { isOverControls = $0 }
                        }
                    }
                    .overlay(alignment: .topLeading) { refinement }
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
            Button {
                view.fit()
            } label: {
                frosted(Text("Zoom to Fit"))
            }
            .help("Zoom to Fit (⌘0)")
            Menu {
                ForEach(OrbitCamera.Preset.allCases) { preset in
                    Button(preset.rawValue) { view.look(preset) }
                        .keyboardShortcut(preset.shortcut)
                }
            } label: {
                frosted(
                    HStack(spacing: 6) {
                        Text("View")
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                    }
                )
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .padding(12)
    }

    private func frosted(_ label: some View) -> some View {
        label
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .modifier(FrostedGlass(RoundedRectangle(cornerRadius: 6)))
    }

    /// How far along the finer measuring is, while the coarser result is shown.
    @ViewBuilder private var refinement: some View {
        if let done = model.refinement {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Refining…")
                    Spacer()
                    Text(done, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                bar(done)
                if showsDetails {
                    details(done)
                }
            }
            .font(.system(size: 11))
            .frame(width: 200)
            .contentShape(Rectangle())
            .onHover { showsDetails = $0 }
            .onDisappear { showsDetails = false }
            .padding(12)
            .accessibilityElement(children: .combine)
        }
    }

    /// The figures behind the progress bar, shown while the pointer is over it.
    private func details(_ done: Double) -> some View {
        // Ticks, so the times keep moving between results.
        TimelineView(.periodic(from: model.details.started, by: 1)) { timeline in
            let figures = model.details
            let elapsed = max(timeline.date.timeIntervalSince(figures.started), 0)
            // Too little done to guess from.
            let remaining = done > 0.02 ? elapsed * (1 - done) / done : nil
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 3) {
                row("Progress", done.formatted(.percent.precision(.fractionLength(0))))
                row("Elapsed", Self.time(elapsed))
                row("Remaining", remaining.map(Self.time) ?? "—")
                row("Cube size", model.grid.map { Self.number($0.cellSize) } ?? "—")
                row("Cubes done", figures.cubesDone.formatted())
                row("Cubes left", figures.cubesRemaining.formatted())
                row(
                    "Average error",
                    "\(Self.number(figures.averageError)) (\(figures.averageErrorShare.formatted(.percent.precision(.fractionLength(1)))))"
                )
            }
            .monospacedDigit()
        }
        .padding(8)
        .frame(width: 200, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }

    private func row(_ name: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(name)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .gridColumnAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private static func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded()).formatted(.time(pattern: .minuteSecond))
    }

    /// A progress bar that fills with gray; the system's takes the accent color.
    private func bar(_ done: Double) -> some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                GeometryReader { space in
                    Capsule()
                        .fill(.gray)
                        .frame(width: space.size.width * done)
                }
            }
            .frame(height: 6)
    }

    /// The thickness under the pointer, beside it.
    @ViewBuilder private var readout: some View {
        if let readout = model.readout, !showsDetails, !isOverControls {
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
            // Using the axis buttons or the slider turns the section view on, so
            // they stay enabled. No axis is marked while it is off.
            Picker(
                "Axis",
                selection: Binding<SectionCut.Axis?>(
                    get: { model.isSectioned ? model.cut.axis : nil },
                    set: { if let axis = $0 { model.section(along: axis) } }
                )
            ) {
                ForEach(SectionCut.Axis.allCases) { axis in
                    Text(verbatim: axis.title).tag(Optional(axis))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .modifier(LooksDisabled(!model.isSectioned))
            Slider(value: $model.cut.position, in: model.cutRange) { isEditing in
                if isEditing { model.isSectioned = true }
            }
            .accessibilityLabel("Position")
            .modifier(LooksDisabled(!model.isSectioned))
            Group {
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

/// Greys a control out while leaving it usable.
private struct LooksDisabled: ViewModifier {
    let isDimmed: Bool

    init(_ isDimmed: Bool) {
        self.isDimmed = isDimmed
    }

    func body(content: Content) -> some View {
        content
            .saturation(isDimmed ? 0 : 1)
            .opacity(isDimmed ? 0.5 : 1)
    }
}

/// A blur of whatever lies behind, kept when the window is not the active one.
private struct FrostedGlass<Outline: Shape>: ViewModifier {
    let outline: Outline

    init(_ outline: Outline) {
        self.outline = outline
    }

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: outline)
            .materialActiveAppearance(.active)
    }
}

/// One window per analysis.
struct WallThicknessWindow: Scene {
    static let id = "wall-thickness"

    var body: some Scene {
        WindowGroup("Check Wall Thickness", id: Self.id, for: WallThicknessRequest.self) { $request in
            if let request {
                WallThicknessView(source: request.source, directory: request.directory)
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
