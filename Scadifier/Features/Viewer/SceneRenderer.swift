import AppKit
import MetalKit
import simd

/// Draws a mesh over a ground grid and axes.
final class SceneRenderer {
    static let sampleCount = 4
    static let colorFormat = MTLPixelFormat.bgra8Unorm
    static let depthFormat = MTLPixelFormat.depth32Float

    private struct Uniforms {
        var viewProjection: simd_float4x4
        var view: simd_float4x4
    }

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
    private let writeDepth: MTLDepthStencilState
    private let readDepth: MTLDepthStencilState

    private(set) var mesh = Mesh()
    private var meshBuffer: MTLBuffer?
    private var overlayBuffer: MTLBuffer?

    init?(theme: ViewerTheme = .scadifier) {
        guard let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = try? device.makeLibrary(source: ViewerShaders.source, options: nil)
        else { return nil }
        func pipeline(_ vertex: String, _ fragment: String, blended: Bool) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.rasterSampleCount = Self.sampleCount
            descriptor.depthAttachmentPixelFormat = Self.depthFormat
            let color = descriptor.colorAttachments[0]
            color?.pixelFormat = Self.colorFormat
            if blended {
                color?.isBlendingEnabled = true
                color?.sourceRGBBlendFactor = .sourceAlpha
                color?.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color?.sourceAlphaBlendFactor = .one
                color?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        func depth(write: Bool) -> MTLDepthStencilState? {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = .lessEqual
            descriptor.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: descriptor)
        }
        guard let opaque = pipeline("meshVertex", "meshFragment", blended: false),
            let translucent = pipeline("meshVertex", "meshFragment", blended: true),
            let lines = pipeline("lineVertex", "lineFragment", blended: true),
            let writeDepth = depth(write: true), let readDepth = depth(write: false)
        else { return nil }
        self.device = device
        self.theme = theme
        self.queue = queue
        self.opaque = opaque
        self.translucent = translucent
        self.lines = lines
        self.writeDepth = writeDepth
        self.readDepth = readDepth
    }

    func show(_ mesh: Mesh) {
        self.mesh = mesh
        meshBuffer = buffer(mesh.vertices)
        overlayBuffer = buffer(mesh.overlay)
    }

    private func buffer(_ vertices: [Mesh.Vertex]) -> MTLBuffer? {
        vertices.withUnsafeBytes { bytes in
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
        showsGrid: Bool
    ) {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
            let commands = queue.makeCommandBuffer()
        else { return }
        encode(
            into: commands,
            pass: pass,
            camera: camera,
            showsGrid: showsGrid,
            size: view.drawableSize,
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
        size: CGSize,
        appearance: NSAppearance
    ) {
        var background = SIMD4<Float>()
        var gridLines: [LineVertex] = []
        appearance.performAsCurrentDrawingAppearance {
            background = components(theme.background)
            if showsGrid { gridLines = grid() }
        }
        pass.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(background.x),
            green: Double(background.y),
            blue: Double(background.z),
            alpha: 1
        )
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }

        let aspect = Float(size.width / max(size.height, 1))
        let step = Self.gridStep(for: mesh)
        let reach = (mesh.radius + simd_distance(mesh.center, camera.target)) * 2 + step * 60
        let view = camera.viewMatrix
        var uniforms = Uniforms(
            viewProjection: camera.projectionMatrix(aspect: aspect, reach: reach) * view,
            view: view
        )
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)

        let opaqueCount = mesh.opaqueVertexCount
        if let meshBuffer, opaqueCount > 0 {
            encoder.setRenderPipelineState(opaque)
            encoder.setDepthStencilState(writeDepth)
            encoder.setVertexBuffer(meshBuffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: opaqueCount)
        }
        if !gridLines.isEmpty,
            let buffer = device.makeBuffer(
                bytes: gridLines,
                length: gridLines.count * MemoryLayout<LineVertex>.stride
            )
        {
            encoder.setRenderPipelineState(lines)
            encoder.setDepthStencilState(readDepth)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: gridLines.count)
        }
        if let meshBuffer, mesh.vertices.count > opaqueCount {
            encoder.setRenderPipelineState(translucent)
            encoder.setDepthStencilState(readDepth)
            encoder.setVertexBuffer(meshBuffer, offset: 0, index: 0)
            encoder.drawPrimitives(
                type: .triangle,
                vertexStart: opaqueCount,
                vertexCount: mesh.vertices.count - opaqueCount
            )
        }
        if let overlayBuffer {
            // Last, and nudged forward so it wins over faces it shares with the model.
            encoder.setRenderPipelineState(translucent)
            encoder.setDepthStencilState(readDepth)
            encoder.setDepthBias(-2, slopeScale: -1, clamp: -0.001)
            encoder.setVertexBuffer(overlayBuffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.overlay.count)
        }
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
        appearance: NSAppearance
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
        encode(
            into: commands,
            pass: pass,
            camera: camera,
            showsGrid: showsGrid,
            size: size,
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
