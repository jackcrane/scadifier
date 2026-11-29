import AppKit
import MetalKit
import simd

/// Draws a mesh over a ground grid and axes, in one of the render styles.
final class SceneRenderer {
    static let sampleCount = 4
    static let colorFormat = MTLPixelFormat.bgra8Unorm
    /// With a stencil, which section views use to find the cut face.
    static let depthFormat = MTLPixelFormat.depth32Float_stencil8

    private struct Uniforms {
        var viewProjection: simd_float4x4
        var view: simd_float4x4
        var eye: SIMD4<Float>
        var back: SIMD4<Float>
        var viewport: SIMD2<Float>
        var lineWidth: Float
        var bed: Float
        /// What is kept is where `dot(section.xyz, point) + section.w` is not negative.
        var section: SIMD4<Float>
    }

    /// Where the thickness colors lie in the model, and what they are. `origin.w` is
    /// how many samples look into a wall from its surface, `size.w` how far apart.
    private struct Field {
        var origin: SIMD4<Float>
        var size: SIMD4<Float>
        var low, middle, high: SIMD4<Float>
        /// The color of the cut face's hatching, and in w how far apart its lines are.
        var hatch = SIMD4<Float>()
        /// In x, the thickest a ray measures; in y, one over the largest thickness.
        var thin = SIMD4<Float>()
    }

    /// How the mesh's triangles are colored; the modes match the shader's.
    private struct Surface {
        enum Mode: UInt32 {
            case lit, flat, overhangs, seeThrough, unlit
        }

        var color = SIMD4<Float>()
        var mark = SIMD4<Float>()
        var mode: UInt32

        init(_ mode: Mode, color: SIMD4<Float> = .zero, mark: SIMD4<Float> = .zero) {
            self.mode = mode.rawValue
            self.color = color
            self.mark = mark
        }
    }

    private struct Stroke {
        var color = SIMD4<Float>()
        var background = SIMD4<Float>()
        var dash: Float = 0
        var strength: Float = 1
        var usesBodyColor: UInt32 = 0
    }

    /// The theme's colors, resolved for one appearance.
    private struct Palette {
        var background, edge, surfaceEdge, printable, overhang: SIMD4<Float>
    }

    /// In points.
    private static let edgeWidth: Float = 1

    private struct LineVertex {
        var x, y, z: Float
        var r, g, b, a: Float
    }

    let device: MTLDevice
    let theme: ViewerTheme
    private let queue: MTLCommandQueue
    private let opaque: MTLRenderPipelineState
    private let translucent: MTLRenderPipelineState
    private let lines: MTLRenderPipelineState
    private let edges: MTLRenderPipelineState
    private let writeDepth: MTLDepthStencilState
    private let readDepth: MTLDepthStencilState
    /// Draws only what something is in front of.
    private let behind: MTLDepthStencilState
    private let ignoreDepth: MTLDepthStencilState
    private let thickness: MTLRenderPipelineState
    private let cap: MTLRenderPipelineState
    /// Counts surfaces into the stencil without drawing.
    private let count: MTLRenderPipelineState
    /// Lines where the section plane crosses the surface.
    private let outline: MTLRenderPipelineState
    private let countStencil: MTLDepthStencilState
    /// Draws only where the count came out other than zero.
    private let capStencil: MTLDepthStencilState

    private(set) var mesh = Mesh()
    private var meshBuffer: MTLBuffer?
    private var overlayBuffer: MTLBuffer?
    private var edgeBuffer: MTLBuffer?
    /// Set to color the mesh by wall thickness instead of in a render style.
    private var field: (uniforms: Field, texture: MTLTexture, across: MTLTexture)?
    /// The surface in the small triangles it is colored by, and what rays found.
    private var pieceBuffer: MTLBuffer?
    private var thinBuffer: MTLBuffer?
    private var pieceCount = 0
    var section: SectionCut?

    init?(theme: ViewerTheme = .scadifier) {
        guard let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = try? device.makeLibrary(source: ViewerShaders.source, options: nil)
        else { return nil }
        func pipeline(
            _ vertex: String,
            _ fragment: String,
            blended: Bool,
            draws: Bool = true
        ) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.rasterSampleCount = Self.sampleCount
            descriptor.depthAttachmentPixelFormat = Self.depthFormat
            descriptor.stencilAttachmentPixelFormat = Self.depthFormat
            let color = descriptor.colorAttachments[0]
            color?.pixelFormat = Self.colorFormat
            if !draws { color?.writeMask = [] }
            if blended {
                color?.isBlendingEnabled = true
                color?.sourceRGBBlendFactor = .sourceAlpha
                color?.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color?.sourceAlphaBlendFactor = .one
                color?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        func depth(
            write: Bool,
            compare: MTLCompareFunction = .lessEqual
        ) -> MTLDepthStencilState? {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = compare
            descriptor.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: descriptor)
        }
        func stencil(
            write: Bool,
            compare: MTLCompareFunction,
            front: (MTLCompareFunction, MTLStencilOperation),
            back: (MTLCompareFunction, MTLStencilOperation)
        ) -> MTLDepthStencilState? {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = compare
            descriptor.isDepthWriteEnabled = write
            func face(_ test: MTLCompareFunction, _ pass: MTLStencilOperation) -> MTLStencilDescriptor {
                let face = MTLStencilDescriptor()
                face.stencilCompareFunction = test
                face.depthStencilPassOperation = pass
                return face
            }
            descriptor.frontFaceStencil = face(front.0, front.1)
            descriptor.backFaceStencil = face(back.0, back.1)
            return device.makeDepthStencilState(descriptor: descriptor)
        }
        guard
            let thickness = pipeline("thicknessVertex", "thicknessFragment", blended: false),
            let cap = pipeline("capVertex", "thicknessFragment", blended: false),
            let count = pipeline("countVertex", "countFragment", blended: false, draws: false),
            let outline = pipeline("outlineVertex", "edgeFragment", blended: true),
            let countStencil = stencil(
                write: false,
                compare: .always,
                front: (.always, .incrementWrap),
                back: (.always, .decrementWrap)
            ),
            // The reference value is 0.
            let capStencil = stencil(
                write: true,
                compare: .lessEqual,
                front: (.notEqual, .keep),
                back: (.notEqual, .keep)
            )
        else { return nil }
        guard let opaque = pipeline("meshVertex", "meshFragment", blended: false),
            let translucent = pipeline("meshVertex", "meshFragment", blended: true),
            let lines = pipeline("lineVertex", "lineFragment", blended: true),
            let edges = pipeline("edgeVertex", "edgeFragment", blended: true),
            let writeDepth = depth(write: true), let readDepth = depth(write: false),
            let behind = depth(write: false, compare: .greater),
            let ignoreDepth = depth(write: false, compare: .always)
        else { return nil }
        self.device = device
        self.theme = theme
        self.queue = queue
        self.opaque = opaque
        self.translucent = translucent
        self.lines = lines
        self.writeDepth = writeDepth
        self.readDepth = readDepth
        self.edges = edges
        self.behind = behind
        self.ignoreDepth = ignoreDepth
        self.thickness = thickness
        self.cap = cap
        self.count = count
        self.outline = outline
        self.countStencil = countStencil
        self.capStencil = capStencil
    }

    /// - Parameter grid: colors the surface by wall thickness.
    func show(_ mesh: Mesh, thickness grid: ThicknessGrid? = nil) {
        field = grid.flatMap(field)
        pieceBuffer = grid.flatMap { buffer($0.pieces) }
        thinBuffer = grid.flatMap { buffer($0.thin) }
        pieceCount = grid?.pieces.count ?? 0
        self.mesh = mesh
        meshBuffer = buffer(mesh.vertices)
        overlayBuffer = buffer(mesh.overlay)
        edgeBuffer = buffer(mesh.edges)
    }

    private func field(
        of grid: ThicknessGrid
    ) -> (uniforms: Field, texture: MTLTexture, across: MTLTexture)? {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rg16Unorm
        descriptor.width = Int(grid.counts.x)
        descriptor.height = Int(grid.counts.y)
        descriptor.depth = Int(grid.counts.z)
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let row = descriptor.width * MemoryLayout<SIMD2<UInt16>>.stride
        grid.texels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake3D(0, 0, 0, descriptor.width, descriptor.height, descriptor.depth),
                mipmapLevel: 0,
                slice: 0,
                withBytes: base,
                bytesPerRow: row,
                bytesPerImage: row * descriptor.height
            )
        }
        descriptor.pixelFormat = .rgba8Snorm
        guard let across = device.makeTexture(descriptor: descriptor) else { return nil }
        let wide = descriptor.width * MemoryLayout<SIMD4<Int8>>.stride
        grid.across.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            across.replace(
                region: MTLRegionMake3D(0, 0, 0, descriptor.width, descriptor.height, descriptor.depth),
                mipmapLevel: 0,
                slice: 0,
                withBytes: base,
                bytesPerRow: wide,
                bytesPerImage: wide * descriptor.height
            )
        }
        let size = SIMD3<Float>(grid.counts) * grid.cellSize
        let colors = ThicknessColors.stops.map { SIMD4($0.x, $0.y, $0.z, 1) }
        let uniforms = Field(
            origin: SIMD4(grid.origin.x, grid.origin.y, grid.origin.z, Float(grid.inwardSteps)),
            size: SIMD4(size.x, size.y, size.z, grid.inwardStep),
            low: colors[0],
            middle: colors[1],
            high: colors[2],
            thin: SIMD4(
                grid.thinLimit,
                1 / max(grid.maximumThickness, .leastNormalMagnitude),
                0,
                0
            )
        )
        return (uniforms, texture, across)
    }

    private func buffer<Element>(_ elements: [Element]) -> MTLBuffer? {
        elements.withUnsafeBytes { bytes in
            // A program that draws nothing gives an empty mesh, and Metal asserts on
            // a zero-length buffer. An empty array still has a base address.
            guard let base = bytes.baseAddress, bytes.count > 0, bytes.count <= device.maxBufferLength
            else { return nil }
            return device.makeBuffer(bytes: base, length: bytes.count, options: .storageModeShared)
        }
    }

    /// Spacing of the grid: a power of ten that suits the model's size.
    static func gridStep(for mesh: Mesh) -> Float {
        let extent = mesh.isEmpty ? 50 : max(mesh.size.x, mesh.size.y, mesh.size.z)
        return pow(10, (log10(max(extent, 0.01) / 2.5)).rounded(.down))
    }

    func draw(
        in view: MTKView,
        camera: OrbitCamera,
        showsGrid: Bool,
        style: RenderStyle
    ) {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
            let commands = queue.makeCommandBuffer()
        else { return }
        encode(
            into: commands,
            pass: pass,
            camera: camera,
            showsGrid: showsGrid,
            style: style,
            size: view.drawableSize,
            scale: view.bounds.width > 0 ? view.drawableSize.width / view.bounds.width : 2,
            appearance: view.effectiveAppearance
        )
        commands.present(drawable)
        commands.commit()
    }

    private func encode(
        into commands: MTLCommandBuffer,
        pass: MTLRenderPassDescriptor,
        camera: OrbitCamera,
        showsGrid: Bool,
        style: RenderStyle,
        size: CGSize,
        scale: CGFloat,
        appearance: NSAppearance
    ) {
        var palette = Palette(
            background: .zero,
            edge: .zero,
            surfaceEdge: .zero,
            printable: .zero,
            overhang: .zero
        )
        var gridLines: [LineVertex] = []
        appearance.performAsCurrentDrawingAppearance {
            palette = Palette(
                background: components(theme.background),
                edge: components(theme.edge),
                surfaceEdge: components(theme.surfaceEdge),
                printable: components(theme.printable),
                overhang: components(theme.overhang)
            )
            if showsGrid { gridLines = grid() }
        }
        pass.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(palette.background.x),
            green: Double(palette.background.y),
            blue: Double(palette.background.z),
            alpha: 1
        )
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }

        let aspect = Float(size.width / max(size.height, 1))
        let step = Self.gridStep(for: mesh)
        let reach = (mesh.radius + simd_distance(mesh.center, camera.target)) * 2 + step * 60
        let view = camera.viewMatrix
        let back = camera.back
        let eye = camera.eye
        var uniforms = Uniforms(
            viewProjection: camera.projectionMatrix(aspect: aspect, reach: reach) * view,
            view: view,
            eye: SIMD4(eye.x, eye.y, eye.z, camera.isOrthographic ? 1 : 0),
            back: SIMD4(back.x, back.y, back.z, camera.distance * 0.001),
            viewport: SIMD2(Float(size.width), Float(size.height)),
            lineWidth: Self.edgeWidth * Float(scale),
            bed: mesh.minimum.z,
            // With no cut, a plane that keeps everything.
            section: section?.plane ?? SIMD4(0, 0, 0, 1)
        )
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)

        func triangles(
            _ range: Range<Int>,
            _ surface: Surface,
            _ pipeline: MTLRenderPipelineState,
            _ depth: MTLDepthStencilState
        ) {
            guard let meshBuffer, !range.isEmpty else { return }
            var surface = surface
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBuffer(meshBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&surface, length: MemoryLayout<Surface>.stride, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: range.lowerBound, vertexCount: range.count)
        }
        func strokeEdges(_ stroke: Stroke, _ depth: MTLDepthStencilState) {
            guard let edgeBuffer else { return }
            var stroke = stroke
            encoder.setRenderPipelineState(edges)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBuffer(edgeBuffer, offset: 0, index: 0)
            encoder.setFragmentBytes(&stroke, length: MemoryLayout<Stroke>.stride, index: 0)
            encoder.drawPrimitives(
                type: .triangle,
                vertexStart: 0,
                vertexCount: 6,
                instanceCount: mesh.edges.count
            )
        }

        let opaqueRange = 0..<mesh.opaqueVertexCount
        let translucentRange = mesh.opaqueVertexCount..<mesh.vertices.count
        let everything = 0..<mesh.vertices.count

        /// A line in `color`, or without one, in the color of the body it belongs to.
        func line(_ color: SIMD4<Float>? = nil, strength: Float = 1, dash: Float = 0) -> Stroke {
            Stroke(
                color: color ?? .zero,
                background: palette.background,
                dash: dash,
                strength: strength,
                usesBodyColor: color == nil ? 1 : 0
            )
        }

        if let field {
            drawGrid(gridLines, with: encoder)
            drawThickness(field, with: encoder)
            if section?.isSliceOnly != true {
                strokeEdges(line(palette.surfaceEdge), readDepth)
            }
            if section != nil, let meshBuffer {
                // Around the cut face, where the cut sides end.
                var stroke = line(palette.surfaceEdge)
                encoder.setRenderPipelineState(outline)
                encoder.setDepthStencilState(readDepth)
                encoder.setVertexBuffer(meshBuffer, offset: 0, index: 0)
                encoder.setFragmentBytes(&stroke, length: MemoryLayout<Stroke>.stride, index: 0)
                encoder.drawPrimitives(
                    type: .triangle,
                    vertexStart: 0,
                    vertexCount: 6,
                    instanceCount: mesh.triangleCount
                )
            }
            return
        }

        // Surfaces that write depth come first.
        switch style {
        case .shaded:
            triangles(opaqueRange, Surface(.lit), opaque, writeDepth)
        case .overhangs:
            let surface = Surface(.overhangs, color: palette.printable, mark: palette.overhang)
            triangles(everything, surface, opaque, writeDepth)
        case .shadedWithEdges, .outline, .hiddenLines:
            // Set back a little, so the lines along them win.
            encoder.setDepthBias(1, slopeScale: 1.5, clamp: 0.001)
            if style == .shadedWithEdges {
                triangles(opaqueRange, Surface(.lit), opaque, writeDepth)
            } else {
                // Painted like the background: there only to hide what is behind.
                triangles(everything, Surface(.flat, color: palette.background), opaque, writeDepth)
            }
            encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
        case .wireframe, .xray:
            break
        }

        drawGrid(gridLines, with: encoder)

        switch style {
        case .shaded:
            triangles(translucentRange, Surface(.lit), translucent, readDepth)
        case .shadedWithEdges:
            triangles(translucentRange, Surface(.lit), translucent, readDepth)
            strokeEdges(line(palette.surfaceEdge), readDepth)
        case .outline:
            strokeEdges(line(), readDepth)
        case .hiddenLines:
            strokeEdges(line(strength: 0.65, dash: 4 * Float(scale)), behind)
            strokeEdges(line(), readDepth)
        case .wireframe:
            encoder.setTriangleFillMode(.lines)
            triangles(everything, Surface(.unlit), translucent, ignoreDepth)
            encoder.setTriangleFillMode(.fill)
        case .xray:
            triangles(everything, Surface(.seeThrough), translucent, ignoreDepth)
            strokeEdges(line(palette.edge, strength: 0.55), ignoreDepth)
        case .overhangs:
            break
        }

        if let overlayBuffer {
            // Last, and nudged forward so it wins over faces it shares with the model.
            var surface = Surface(.lit)
            encoder.setRenderPipelineState(translucent)
            encoder.setDepthStencilState(readDepth)
            encoder.setDepthBias(-2, slopeScale: -1, clamp: -0.001)
            encoder.setVertexBuffer(overlayBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&surface, length: MemoryLayout<Surface>.stride, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.overlay.count)
        }
    }

    private func drawGrid(_ gridLines: [LineVertex], with encoder: MTLRenderCommandEncoder) {
        guard !gridLines.isEmpty,
            let buffer = device.makeBuffer(
                bytes: gridLines,
                length: gridLines.count * MemoryLayout<LineVertex>.stride
            )
        else { return }
        encoder.setRenderPipelineState(lines)
        encoder.setDepthStencilState(readDepth)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: gridLines.count)
    }

    /// The model's surface in thickness colors and, when it is cut, the face of the cut.
    private func drawThickness(
        _ field: (uniforms: Field, texture: MTLTexture, across: MTLTexture),
        with encoder: MTLRenderCommandEncoder
    ) {
        guard let meshBuffer else { return }
        var uniforms = field.uniforms
        // Spaced to suit the model's size, so it stays put on the face while zooming.
        uniforms.hatch = SIMD4(0.42, 0.42, 0.44, max(mesh.radius, 0.001) / 10)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Field>.stride, index: 2)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Field>.stride, index: 2)
        encoder.setFragmentTexture(field.texture, index: 0)
        encoder.setFragmentTexture(field.across, index: 1)
        encoder.setVertexBuffer(meshBuffer, offset: 0, index: 0)
        func surface(_ pipeline: MTLRenderPipelineState, _ depth: MTLDepthStencilState) {
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depth)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.vertices.count)
        }

        if let section {
            // A ray that sees into the cut model leaves it more or less often than it
            // enters, so the count there is not zero. That is where the cut face is.
            surface(count, countStencil)

            let axis = section.axis.rawValue
            let (u, v) = ((axis + 1) % 3, (axis + 2) % 3)
            let margin = mesh.radius * 0.01
            let corners: [SIMD4<Float>] = [(0, 0), (1, 0), (0, 1), (1, 1)].map { (i, j) in
                var corner = SIMD4<Float>(0, 0, 0, 1)
                corner[axis] = section.position
                corner[u] = i == 0 ? mesh.minimum[u] - margin : mesh.maximum[u] + margin
                corner[v] = j == 0 ? mesh.minimum[v] - margin : mesh.maximum[v] + margin
                return corner
            }
            encoder.setRenderPipelineState(cap)
            encoder.setDepthStencilState(capStencil)
            encoder.setStencilReferenceValue(0)
            encoder.setVertexBytes(corners, length: MemoryLayout<SIMD4<Float>>.stride * 4, index: 0)
            // Slightly forward, so it wins over surfaces lying in the cut.
            encoder.setDepthBias(-1, slopeScale: -1, clamp: -0.001)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.setVertexBuffer(meshBuffer, offset: 0, index: 0)
            if section.isSliceOnly {
                encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
                return
            }
        }
        guard let pieceBuffer, let thinBuffer else { return }
        // Set back a little, so the edges along it win.
        encoder.setDepthBias(1, slopeScale: 1.5, clamp: 0.001)
        encoder.setRenderPipelineState(thickness)
        encoder.setDepthStencilState(writeDepth)
        encoder.setVertexBuffer(pieceBuffer, offset: 0, index: 0)
        encoder.setVertexBuffer(thinBuffer, offset: 0, index: 3)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: pieceCount)
        encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
    }

    private func components(_ color: ThemeColor) -> SIMD4<Float> {
        guard let c = color.nsColor.usingColorSpace(.sRGB) else { return SIMD4(0, 0, 0, 1) }
        return SIMD4(
            Float(c.redComponent),
            Float(c.greenComponent),
            Float(c.blueComponent),
            Float(c.alphaComponent)
        )
    }

    /// Lines on the XY plane around the origin and the model, then the three axes.
    private func grid() -> [LineVertex] {
        let step = Self.gridStep(for: mesh)
        let furthest = max(
            abs(mesh.minimum.x),
            abs(mesh.maximum.x),
            abs(mesh.minimum.y),
            abs(mesh.maximum.y)
        )
        let count = min(200, max(10, Int((furthest / step).rounded(.up)) + 5))
        let end = Float(count) * step
        var result: [LineVertex] = []
        func line(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ color: SIMD4<Float>) {
            for p in [a, b] {
                result.append(
                    LineVertex(x: p.x, y: p.y, z: p.z, r: color.x, g: color.y, b: color.z, a: color.w)
                )
            }
        }
        let minor = components(theme.grid)
        let major = components(theme.gridMajor)
        for index in -count...count where index != 0 {
            let offset = Float(index) * step
            let color = index % 10 == 0 ? major : minor
            line(SIMD3(offset, -end, 0), SIMD3(offset, end, 0), color)
            line(SIMD3(-end, offset, 0), SIMD3(end, offset, 0), color)
        }
        for (axis, color) in [
            (SIMD3<Float>(1, 0, 0), components(theme.axisX)),
            (SIMD3<Float>(0, 1, 0), components(theme.axisY)),
            (SIMD3<Float>(0, 0, 1), components(theme.axisZ)),
        ] {
            line(.zero, axis * end, color)
            line(.zero, -axis * end, SIMD4(color.x, color.y, color.z, color.w * 0.3))
        }
        return result
    }

    /// Draws one frame off screen, for still pictures.
    func image(
        size: CGSize,
        camera: OrbitCamera,
        showsGrid: Bool,
        appearance: NSAppearance,
        style: RenderStyle = .shaded
    ) -> CGImage? {
        let (width, height) = (Int(size.width), Int(size.height))
        func texture(
            _ format: MTLPixelFormat,
            samples: Int,
            usage: MTLTextureUsage,
            storage: MTLStorageMode
        ) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format,
                width: width,
                height: height,
                mipmapped: false
            )
            descriptor.textureType = samples > 1 ? .type2DMultisample : .type2D
            descriptor.sampleCount = samples
            descriptor.usage = usage
            descriptor.storageMode = storage
            return device.makeTexture(descriptor: descriptor)
        }
        guard
            let color = texture(
                Self.colorFormat,
                samples: Self.sampleCount,
                usage: .renderTarget,
                storage: .private
            ),
            let resolved = texture(
                Self.colorFormat,
                samples: 1,
                usage: .renderTarget,
                storage: .shared
            ),
            let depth = texture(
                Self.depthFormat,
                samples: Self.sampleCount,
                usage: .renderTarget,
                storage: .private
            ),
            let commands = queue.makeCommandBuffer()
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = resolved
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.stencilAttachment.texture = depth
        pass.stencilAttachment.loadAction = .clear
        encode(
            into: commands,
            pass: pass,
            camera: camera,
            showsGrid: showsGrid,
            style: style,
            size: size,
            // Still pictures are made for Retina screens.
            scale: 2,
            appearance: appearance
        )
        commands.commit()
        commands.waitUntilCompleted()

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        resolved.getBytes(
            &pixels,
            bytesPerRow: width * 4,
            from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0
        )
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: info),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}
