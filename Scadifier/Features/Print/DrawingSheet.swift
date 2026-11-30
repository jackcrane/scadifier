import AppKit
import simd

/// A landscape sheet with front, top and right views in third-angle projection, a
/// shaded picture, and a title block in the bottom right corner.
nonisolated struct DrawingSheet: Sendable {
    /// Front, top and right.
    var views: [ProjectedView]
    var picture: CGImage?
    var info: DrawingInfo
    var paper: CGSize
    /// For the front, top and right views, as `dimensions(of:)` laid them out.
    var annotations: [[DimensionLayout.Annotation]] = []

    private static let margin: CGFloat = 24
    private static let titleWidth: CGFloat = 190
    /// The shorter side of the least room the three-dimensional picture is given.
    private static let smallestPicture: CGFloat = 140
    private static let largestPicture: CGFloat = 260
    private static let rowHeight: CGFloat = 20
    private static let commentsHeight: CGFloat = 40
    /// Kept clear at the bottom of the views for the ruler.
    private static let rulerStrip: CGFloat = 34
    /// The viewer's dimensions are sized for a screen; this many of their points go
    /// to one on paper.
    private static let reduction: CGFloat = 1.6

    private var border: CGRect {
        CGRect(origin: .zero, size: paper).insetBy(dx: Self.margin, dy: Self.margin)
    }

    /// One row of the title block: the cells across it, each a heading and its value.
    private struct Row {
        var cells: [(String, String)]
        var height = DrawingSheet.rowHeight
    }

    private var project: String { info.project.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var comments: String { info.comments.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Project and comments have rows only when something is in them.
    private var titleRows: [Row] {
        var rows: [Row] = []
        if !project.isEmpty { rows.append(Row(cells: [(String(localized: "PROJECT"), project)])) }
        rows += [
            Row(cells: [(String(localized: "PART NAME"), info.part)]),
            Row(cells: [(String(localized: "NAME"), info.name), (String(localized: "DATE"), info.date)]),
            Row(cells: [
                (String(localized: "SCALE"), DrawingInfo.ratio(scale)),
                (String(localized: "UNITS"), info.units.rawValue),
            ]),
        ]
        if !comments.isEmpty {
            rows.append(
                Row(cells: [(String(localized: "COMMENTS"), comments)], height: Self.commentsHeight)
            )
        }
        return rows
    }

    private var titleBlock: CGRect {
        // Counted without `titleRows`, whose scale depends on where the block is: part,
        // name and scale, then the rows that may be left out.
        let height =
            Self.rowHeight * (project.isEmpty ? 3 : 4) + (comments.isEmpty ? 0 : Self.commentsHeight)
        return CGRect(
            x: border.maxX - Self.titleWidth,
            y: border.minY,
            width: Self.titleWidth,
            height: height
        )
    }

    /// Model units across and up that the three views take together.
    private var extent: CGSize {
        guard views.count == 3 else { return .zero }
        return CGSize(
            width: CGFloat(views[0].size.x + views[2].size.x),
            height: CGFloat(views[0].size.y + views[1].size.y)
        )
    }

    /// Clear space around each view, which dimensions are placed in.
    private var padding: CGFloat { info.showsDimensions ? 40 : 18 }

    /// Where the front, top and right views and the picture go.
    private struct Placement {
        /// Each view with the clear space around it. No two overlap, so neither do their
        /// dimensions.
        var cells: [CGRect]
        var picture: CGRect
    }

    private func cellSizes(at scale: Double) -> [CGSize] {
        let points = CGFloat(scale * info.units.points)
        return views.map { view in
            CGSize(
                width: CGFloat(view.size.x) * points + padding * 2,
                height: CGFloat(view.size.y) * points + padding * 2
            )
        }
    }

    private static func cells(_ sizes: [CGSize], at origin: CGPoint) -> [CGRect] {
        [
            CGRect(origin: origin, size: sizes[0]),
            CGRect(origin: CGPoint(x: origin.x, y: origin.y + sizes[0].height), size: sizes[1]),
            CGRect(origin: CGPoint(x: origin.x + sizes[0].width, y: origin.y), size: sizes[2]),
        ]
    }

    /// The larger of the room above the right view and the room beside it.
    private func pictureSpace(beside right: CGRect) -> CGRect {
        let above = CGRect(
            x: right.minX,
            y: right.maxY,
            width: border.maxX - right.minX,
            height: border.maxY - right.maxY
        )
        let beside = CGRect(
            x: right.maxX,
            y: titleBlock.maxY,
            width: border.maxX - right.maxX,
            height: border.maxY - titleBlock.maxY
        )
        func side(_ rect: CGRect) -> CGFloat { max(0, min(rect.width, rect.height)) }
        return side(above) >= side(beside) ? above : beside
    }

    /// `nil` if the views at this scale leave no way to keep everything apart.
    private func placement(at scale: Double) -> Placement? {
        guard views.count == 3 else { return nil }
        let sizes = cellSizes(at: scale)
        let size = CGSize(width: sizes[0].width + sizes[2].width, height: sizes[0].height + sizes[1].height)
        let inner = border.insetBy(dx: 4, dy: 4)
        let aboveRuler = border.minY + Self.rulerStrip
        // Either beside the title block, reaching down to the ruler, or all the way
        // across above it.
        let areas = [
            CGRect(
                x: inner.minX,
                y: aboveRuler,
                width: titleBlock.minX - inner.minX,
                height: inner.maxY - aboveRuler
            ),
            CGRect(
                x: inner.minX,
                y: max(aboveRuler, titleBlock.maxY),
                width: inner.width,
                height: inner.maxY - max(aboveRuler, titleBlock.maxY)
            ),
        ]
        for area in areas where size.width <= area.width + 0.5 && size.height <= area.height + 0.5 {
            // In the middle if the picture still has room, and otherwise out of its way.
            for x in [area.midX - size.width / 2, area.minX] {
                for y in [area.midY - size.height / 2, area.minY] {
                    let cells = Self.cells(sizes, at: CGPoint(x: x, y: y))
                    let space = pictureSpace(beside: cells[2])
                    if min(space.width, space.height) >= Self.smallestPicture {
                        return Placement(cells: cells, picture: space)
                    }
                }
            }
        }
        return nil
    }

    /// Paper size over real size.
    var scale: Double {
        if let scale = info.scale { return scale }
        guard views.count == 3, extent.width > 0, extent.height > 0 else { return 1 }
        // No larger than the bare sheet would take, then down until all fits.
        let limit = min(
            (border.width - padding * 4) / extent.width,
            (border.height - padding * 4) / extent.height
        )
        var scale = DrawingInfo.fittingScale(within: Double(limit) / info.units.points)
        for _ in 0..<40 where placement(at: scale) == nil {
            scale = DrawingInfo.fittingScale(within: scale * 0.999)
        }
        return scale
    }

    /// Points on paper for one unit of the model.
    var pointsPerUnit: CGFloat { CGFloat(scale * info.units.points) }

    /// Whether the views stay within their part of the sheet.
    var fits: Bool { views.count != 3 || placement(at: scale) != nil }

    /// A scale too large for the sheet still draws, from the bottom left.
    private var arrangement: Placement {
        if let placement = placement(at: scale) { return placement }
        let cells =
            views.count == 3
            ? Self.cells(
                cellSizes(at: scale),
                at: CGPoint(x: border.minX, y: border.minY + Self.rulerStrip)
            ) : []
        let side = Self.titleWidth
        return Placement(
            cells: cells,
            picture: CGRect(x: border.maxX - side, y: border.maxY - side, width: side, height: side)
        )
    }

    private var cells: [CGRect] { arrangement.cells }

    /// The model's dimensions laid out on the three views, by the viewer's own rules.
    /// Each is given once, in the first view that has a good place for it: front,
    /// then top, then right.
    func dimensions(of measured: ModelDimensions) -> [[DimensionLayout.Annotation]] {
        var placed: Set<Int> = []
        let presets: [OrbitCamera.Preset] = [.front, .top, .right]
        return zip(presets, cells).map { preset, cell in
            let size = CGSize(width: cell.width * Self.reduction, height: cell.height * Self.reduction)
            var camera = OrbitCamera()
            camera.look(preset)
            camera.isOrthographic = true
            camera.target = (measured.minimum + measured.maximum) / 2
            camera.distance =
                Float(size.height / (pointsPerUnit * Self.reduction))
                / (2 * tan(OrbitCamera.fieldOfView / 2))
            // The view's name, at the bottom left.
            let name = CGRect(
                x: padding * Self.reduction,
                y: size.height - 13 * Self.reduction,
                width: 40 * Self.reduction,
                height: 13 * Self.reduction
            )
            let found = DimensionLayout.annotations(
                for: measured,
                camera: camera,
                size: size,
                reserved: [name],
                excluding: placed
            )
            placed.formUnion(found.map(\.id))
            return found
        }
    }

    /// The sheet as a one-page PDF.
    func pdf() -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: paper)
        guard let consumer = CGDataConsumer(data: data),
            let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { return nil }
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.setStrokeColor(gray: 0, alpha: 1)
        drawViews(in: context)
        drawDimensions(in: context)
        drawRuler(in: context)
        drawPicture(in: context)
        drawTitleBlock(in: context)
        context.setLineWidth(1.2)
        context.stroke(border)
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    private func drawViews(in context: CGContext) {
        guard views.count == 3, extent.width > 0 || extent.height > 0 else { return }
        let points = pointsPerUnit
        let names = [String(localized: "FRONT"), String(localized: "TOP"), String(localized: "RIGHT")]

        context.saveGState()
        // A scale too large for the sheet must not run over the title block.
        context.clip(to: border)
        for (index, cell) in cells.enumerated() {
            let view = views[index]
            let corner = CGPoint(x: cell.minX + padding, y: cell.minY + padding)
            func place(_ point: SIMD2<Float>) -> CGPoint {
                CGPoint(
                    x: corner.x + CGFloat(point.x - view.minimum.x) * points,
                    y: corner.y + CGFloat(point.y - view.minimum.y) * points
                )
            }
            func stroke(_ paths: [[SIMD2<Float>]], width: CGFloat, dash: [CGFloat]) {
                context.setLineWidth(width)
                context.setLineDash(phase: 0, lengths: dash)
                context.setLineCap(dash.isEmpty ? .round : .butt)
                context.setLineJoin(.round)
                for path in paths {
                    context.addLines(between: path.map(place))
                }
                context.strokePath()
            }
            stroke(view.hidden, width: 0.5, dash: [3, 2])
            stroke(view.visible, width: 0.9, dash: [])
            Self.draw(
                names[index],
                in: CGRect(x: corner.x, y: cell.minY + 2, width: 80, height: 11),
                size: 7,
                weight: .medium
            )
        }
        context.restoreGState()
    }

    private func drawDimensions(in context: CGContext) {
        guard info.showsDimensions else { return }
        context.saveGState()
        context.clip(to: border)
        context.setLineDash(phase: 0, lengths: [])
        context.setLineCap(.butt)
        context.setLineWidth(0.35)
        context.setFillColor(gray: 0, alpha: 1)
        let font = NSFont.monospacedDigitSystemFont(
            ofSize: DimensionLayout.fontSize / Self.reduction,
            weight: .regular
        )
        for (cell, found) in zip(cells, annotations) {
            // The layout measures from the top left, in its own larger points.
            func place(_ point: CGPoint) -> CGPoint {
                CGPoint(
                    x: cell.minX + point.x / Self.reduction,
                    y: cell.maxY - point.y / Self.reduction
                )
            }
            for annotation in found {
                for (a, b) in annotation.lines {
                    context.strokeLineSegments(between: [place(a), place(b)])
                }
                for (tip, direction) in annotation.arrows {
                    let (length, half): (CGFloat, CGFloat) = (9, 1.5)
                    let base = CGPoint(x: tip.x - direction.dx * length, y: tip.y - direction.dy * length)
                    context.addLines(between: [
                        place(tip),
                        place(CGPoint(x: base.x - direction.dy * half, y: base.y + direction.dx * half)),
                        place(CGPoint(x: base.x + direction.dy * half, y: base.y - direction.dx * half)),
                    ])
                    context.fillPath()
                }
                let text = NSAttributedString(
                    string: annotation.text,
                    attributes: [.font: font, .foregroundColor: NSColor.black]
                )
                let size = text.size()
                let center = place(annotation.label)
                let origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
                context.setFillColor(gray: 1, alpha: 1)
                context.fill(CGRect(origin: origin, size: size))
                context.setFillColor(gray: 0, alpha: 1)
                text.draw(at: origin)
            }
        }
        context.restoreGState()
    }

    /// A ruler in the model's units, drawn at the drawing's scale, so lengths can be
    /// measured off the page however it is copied.
    private func drawRuler(in context: CGContext) {
        let points = pointsPerUnit
        // Numbered steps of 1, 2 or 5 times a power of ten, with room for each number.
        var step = CGFloat(DrawingInfo.roundStep(within: Double(60 / points)))
        let longest: CGFloat = 220
        while step * points > longest { step /= 2 }
        let count = max(1, Int(longest / (step * points)))
        let length = CGFloat(count) * step * points
        let origin = CGPoint(x: border.minX + 16, y: border.minY + 20)
        let height: CGFloat = 12

        context.setLineDash(phase: 0, lengths: [])
        context.setLineCap(.butt)
        context.setLineWidth(0.6)
        context.stroke(CGRect(x: origin.x, y: origin.y, width: length, height: height))
        // Fifths, or tenths where there is room for them.
        let parts = step * points / 10 >= 3 ? 10 : 5
        for index in 0...(count * parts) {
            let x = origin.x + length * CGFloat(index) / CGFloat(count * parts)
            let isNumbered = index % parts == 0
            let tick: CGFloat = isNumbered ? height : index * 2 % parts == 0 ? 8 : 5
            context.strokeLineSegments(between: [
                CGPoint(x: x, y: origin.y + height), CGPoint(x: x, y: origin.y + height - tick),
            ])
            guard isNumbered else { continue }
            let value = Double(step) * Double(index / parts)
            let number = value.formatted(.number.precision(.significantDigits(1...6)).grouping(.never))
            Self.draw(
                index == count * parts ? "\(number) \(info.units.rawValue)" : number,
                in: CGRect(x: x - 2, y: origin.y - 11, width: 60, height: 9),
                size: 7,
                weight: .regular
            )
        }
    }

    private func drawPicture(in context: CGContext) {
        guard let picture else { return }
        let free = arrangement.picture.insetBy(dx: 10, dy: 10)
        let side = CGSize(
            width: min(free.width, Self.largestPicture),
            height: min(free.height, Self.largestPicture)
        )
        let space = CGRect(
            x: free.midX - side.width / 2,
            y: free.midY - side.height / 2,
            width: side.width,
            height: side.height
        )
        let fit = min(space.width / CGFloat(picture.width), space.height / CGFloat(picture.height))
        let size = CGSize(width: CGFloat(picture.width) * fit, height: CGFloat(picture.height) * fit)
        context.interpolationQuality = .high
        context.draw(
            picture,
            in: CGRect(
                x: space.midX - size.width / 2,
                y: space.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
        )
    }

    private func drawTitleBlock(in context: CGContext) {
        context.setLineDash(phase: 0, lengths: [])
        context.setLineWidth(0.8)
        // Over anything that a scale too large for the sheet has run into it.
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(titleBlock)
        var top = titleBlock.maxY
        // The rows are drawn from the top, and `titleBlock` is only as tall as they are.
        for row in titleRows {
            let width = titleBlock.width / CGFloat(row.cells.count)
            for (index, field) in row.cells.enumerated() {
                let cell = CGRect(
                    x: titleBlock.minX + width * CGFloat(index),
                    y: top - row.height,
                    width: width,
                    height: row.height
                )
                context.stroke(cell)
                let inner = cell.insetBy(dx: 4, dy: 2)
                Self.draw(
                    field.0,
                    in: CGRect(x: inner.minX, y: inner.maxY - 6, width: inner.width, height: 6),
                    size: 5,
                    weight: .medium
                )
                Self.draw(
                    field.1,
                    in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: inner.height - 7),
                    size: row.height > Self.rowHeight ? 7 : 8,
                    weight: .regular
                )
            }
            top -= row.height
        }
    }

    /// From the top of `rect`, wrapping, and cut off with an ellipsis if too long.
    private static func draw(_ text: String, in rect: CGRect, size: CGFloat, weight: NSFont.Weight) {
        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight),
                .foregroundColor: NSColor.black,
            ]
        )
    }
}
