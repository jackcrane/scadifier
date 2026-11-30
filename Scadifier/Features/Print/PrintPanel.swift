import PDFKit
import SwiftUI

/// Our own step before the system print dialog: a preview of the drawing beside what
/// goes in its title block.
struct PrintPanel: View {
    /// Followed, so a render that finishes while the panel is up is drawn.
    let viewer: ViewerModel
    let paper: CGSize
    @State var info: DrawingInfo
    /// The drawing to go on to the system dialog with, or `nil` to cancel.
    let finish: (PDFDocument?) -> Void

    @AppStorage(PreferenceKey.drawingAuthor) private var author = ""
    /// `nil` while the lines are being worked out.
    @State private var views: [ProjectedView]?
    @State private var picture: CGImage?
    @State private var document: PDFDocument?
    @State private var preview: NSImage?
    @State private var fits = true
    @State private var measured: ModelDimensions?
    /// The dimensions last laid out, and the drawing they were laid out for.
    @State private var layout: (key: LayoutKey, annotations: [[DimensionLayout.Annotation]])?

    /// What the places of the dimensions depend on.
    private struct LayoutKey: Equatable {
        var pointsPerUnit: CGFloat
        var isMeasured: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ZStack {
                    // Drawn as an image, which unlike `PDFView` does not blank between changes.
                    Color(nsColor: .underPageBackgroundColor)
                    if let preview {
                        Image(nsImage: preview)
                            .resizable()
                            .scaledToFit()
                            .background(.white)
                            // The shadow is the page's, not each thing on it.
                            .compositingGroup()
                            .shadow(radius: 3)
                            .padding(12)
                            .accessibilityLabel("Drawing preview")
                    }
                    if views == nil { ProgressView("Drawing views…") }
                }
                .frame(width: 640)
                Divider()
                form
                    .frame(width: 300)
            }
            Divider()
            HStack {
                if mesh.isEmpty {
                    Text("There is no rendered model to draw.")
                } else if !fits {
                    Text("The views do not fit at this scale.")
                }
                Spacer()
                Button("Cancel") { finish(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Next") { finish(document) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(mesh.isEmpty || views == nil || document == nil || !hasDimensions)
            }
            .padding()
        }
        .frame(height: 560)
        .task(id: mesh) {
            views = nil
            document = nil
            preview = nil
            measured = nil
            layout = nil
            picture = DrawingPicture.image(of: mesh)
            let projected = await ProjectedView.standard(of: mesh)
            guard !Task.isCancelled else { return }
            views = projected
            draw()
            let found = await Self.measure(mesh, isFlat: viewer.model.isFlat)
            guard !Task.isCancelled else { return }
            measured = found
        }
        .task(id: layoutKey) { await layOut() }
        .onChange(of: info) { draw() }
        .onChange(of: info.name) { author = info.name }
    }

    private var mesh: Mesh { viewer.model.mesh }

    private var form: some View {
        Form {
            Section("Title Block") {
                TextField("Project", text: $info.project)
                TextField("Part Name", text: $info.part)
                TextField("Name", text: $info.name)
                TextField("Date", text: $info.date)
            }
            Section("Drawing") {
                Toggle("Dimensions", isOn: $info.showsDimensions)
                Picker("Scale", selection: $info.scale) {
                    Text("Fit").tag(Double?.none)
                    ForEach(DrawingInfo.scales, id: \.self) { scale in
                        Text(DrawingInfo.ratio(scale)).tag(Double?.some(scale))
                    }
                }
                Picker("Units", selection: $info.units) {
                    ForEach(DrawingInfo.Units.allCases) { units in
                        Text(units.rawValue).tag(units)
                    }
                }
            }
            Section("Comments") {
                TextEditor(text: $info.comments)
                    .frame(height: 70)
                    .accessibilityLabel("Comments")
            }
        }
        .formStyle(.grouped)
    }

    private var sheet: DrawingSheet {
        DrawingSheet(views: views ?? [], picture: picture, info: info, paper: paper)
    }

    /// `nil` while no dimensions are wanted, or they cannot be laid out yet.
    private var layoutKey: LayoutKey? {
        guard info.showsDimensions, views != nil else { return nil }
        return LayoutKey(pointsPerUnit: sheet.pointsPerUnit, isMeasured: measured != nil)
    }

    private var hasDimensions: Bool { !info.showsDimensions || layout?.key == layoutKey }

    private func layOut() async {
        guard let key = layoutKey, let measured, layout?.key != key else { return }
        let annotations = await Self.dimensions(on: sheet, of: measured)
        guard !Task.isCancelled else { return }
        layout = (key, annotations)
        draw()
    }

    @concurrent
    nonisolated private static func measure(_ mesh: Mesh, isFlat: Bool) async -> ModelDimensions {
        ModelDimensions(mesh: mesh, isFlat: isFlat)
    }

    @concurrent
    nonisolated private static func dimensions(
        on sheet: DrawingSheet,
        of measured: ModelDimensions
    ) async -> [[DimensionLayout.Annotation]] {
        sheet.dimensions(of: measured)
    }

    private func draw() {
        var sheet = sheet
        // Those laid out for another size would be out of place.
        if let layout, layout.key == layoutKey { sheet.annotations = layout.annotations }
        fits = sheet.fits
        let data = sheet.pdf()
        document = data.flatMap(PDFDocument.init(data:))
        preview = data.flatMap(NSImage.init(data:))
    }
}
