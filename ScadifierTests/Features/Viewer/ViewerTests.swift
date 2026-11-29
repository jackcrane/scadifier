import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
import simd

@testable import Scadifier

/// Renders nothing real; remembers what it was asked.
private actor StubModels: ModelBackend {
    private(set) var sources: [String] = []

    @concurrent
    func render(source: String, directory: URL?) async throws -> RenderedModel {
        await record(source)
        if source.hasPrefix("slow") { try await Task.sleep(for: .seconds(5)) }
        if source.hasPrefix("bad") { throw CompilerFailure(errorDescription: "no") }
        return RenderedModel(messages: [source])
    }

    private func record(_ source: String) { sources.append(source) }
}

@MainActor
private final class Text {
    var value = "one"
}

@Suite(.quick(.seconds(3)))
@MainActor
struct ViewerModelTests {
    private let stub = StubModels()
    private let text = Text()
    // A scratch domain, so tests never touch the app's remembered style.
    private let viewer = ViewerModel(defaults: UserDefaults(suiteName: "ViewerModelTests")!)

    init() {
        viewer.debounce = .milliseconds(30)
        viewer.source = { [text] in text.value }
        viewer.backend = stub
    }

    private func settle(_ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(condition())
    }

    private func edit(_ value: String) {
        text.value = value
        viewer.sourceChanged()
    }

    @Test func rendersOnceTypingPauses() async throws {
        try await settle { viewer.model.messages == ["one"] }
        for value in ["t", "tw", "two"] { edit(value) }
        try await settle { viewer.model.messages == ["two"] }
        #expect(await stub.sources == ["one", "two"])
    }

    @Test func anEditCancelsTheRenderInFlight() async throws {
        edit("slow")
        try await settle { viewer.state == .rendering }
        edit("fast")
        try await settle { viewer.model.messages == ["fast"] }
        #expect(viewer.state == .finished)
    }

    @Test func aFailureKeepsTheLastModel() async throws {
        try await settle { viewer.state == .finished }
        edit("bad")
        try await settle { viewer.state == .failed("no") }
        #expect(viewer.model.messages == ["one"])
        // Undoing back to the rendered text needs no new render.
        edit("one")
        try await settle { viewer.state == .finished }
    }

    @Test func manualModeWaitsToBeAsked() async throws {
        try await settle { viewer.state == .finished }
        viewer.rendersAutomatically = false
        edit("two")
        try await Task.sleep(for: .milliseconds(100))
        #expect(viewer.state == .outdated)
        #expect(await stub.sources == ["one"])
        viewer.render()
        try await settle { viewer.model.messages == ["two"] }
    }

    @Test func editorEditsReachTheViewer() async throws {
        let workspace = Workspace()
        workspace.viewer.debounce = .milliseconds(30)
        workspace.viewer.backend = stub
        workspace.editor.setText("typed();")
        try await settle { workspace.viewer.model.messages == ["typed();"] }
    }

    @Test func gutterMarksReachTheRendererAndNotTheEditor() async throws {
        let workspace = Workspace()
        workspace.viewer.debounce = .milliseconds(30)
        workspace.viewer.backend = stub
        workspace.editor.setText("cube();")
        workspace.editor.waitForSyntax()
        try await settle { workspace.viewer.model.messages == ["cube();"] }
        workspace.editor.toggleHighlight(onLine: 0)
        try await settle { workspace.viewer.model.messages == ["#cube();"] }
        #expect(workspace.editor.text == "cube();")
        #expect(workspace.viewer.source() == "cube();")
        workspace.editor.toggleHighlight(onLine: 0)
        try await settle { workspace.viewer.model.messages == ["cube();"] }
    }
}

@Suite(.quick)
struct MeshEdgesTests {
    @Test func aFlatFacesDiagonalIsNotAnEdge() throws {
        let square = try OFFParser.parse(Data("OFF 4 1 0\n0 0 0\n1 0 0\n1 1 0\n0 1 0\n4 0 1 2 3\n".utf8))
        #expect(square.edges.count == 4)
        #expect(square.edges.allSatisfy { $0.isSharp == 1 })
    }
}

@Suite(.quick)
struct OrbitCameraTests {
    /// Where a point lands, in clip space divided out.
    private func project(_ point: SIMD3<Float>, _ camera: OrbitCamera) -> SIMD3<Float> {
        let clip =
            camera.projectionMatrix(aspect: 1.5, reach: 500) * camera.viewMatrix
            * SIMD4(point.x, point.y, point.z, 1)
        return SIMD3(clip.x, clip.y, clip.z) / clip.w
    }

    @Test(arguments: OrbitCamera.Preset.allCases, [false, true])
    func fittingKeepsTheModelInView(preset: OrbitCamera.Preset, orthographic: Bool) {
        var camera = OrbitCamera()
        camera.isOrthographic = orthographic
        camera.look(preset)
        let center = SIMD3<Float>(10, -5, 3)
        camera.fit(center: center, radius: simd_length(SIMD3<Float>(20, 10, 5)), aspect: 1.5)
        #expect(simd_length(project(center, camera) - SIMD3(0, 0, project(center, camera).z)) < 1e-4)
        for x: Float in [-20, 20] {
            for y: Float in [-10, 10] {
                for z: Float in [-5, 5] {
                    let p = project(center + SIMD3(x, y, z), camera)
                    #expect(abs(p.x) <= 1 && abs(p.y) <= 1 && p.z > 0 && p.z < 1)
                }
            }
        }
    }

    @Test func topViewHasXRightAndYUp() {
        var camera = OrbitCamera()
        camera.look(.top)
        #expect(project(SIMD3(10, 0, 0), camera).x > 0.01)
        #expect(project(SIMD3(0, 10, 0), camera).y > 0.01)
    }

    @Test func panningFollowsThePointer() {
        var camera = OrbitCamera()
        camera.pan(x: 30, y: 20, viewHeight: 400)
        let moved = project(.zero, camera)
        // 30 points right and 20 down in a 600 × 400 view.
        #expect(abs(moved.x - 0.1) < 1e-3)
        #expect(abs(moved.y + 0.1) < 1e-3)
    }
}

@Suite(.quick(.seconds(3)))
@MainActor
struct PresetViewTests {
    @Test func squareViewsAreOrthographicUntilMovedByHand() throws {
        let view = ModelView(renderer: try #require(SceneRenderer()))
        for preset in OrbitCamera.Preset.allCases {
            view.look(preset)
            #expect(view.camera.isOrthographic == (preset != .diagonal))
        }
        view.look(.top)
        let scroll = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: 10,
                wheel2: 0,
                wheel3: 0
            )
        )
        view.scrollWheel(with: try #require(NSEvent(cgEvent: scroll)))
        #expect(!view.camera.isOrthographic)

        // A chosen orthographic view stays so.
        view.prefersOrthographic = true
        view.look(.diagonal)
        view.scrollWheel(with: try #require(NSEvent(cgEvent: scroll)))
        #expect(view.camera.isOrthographic)
    }

    @Test func changingViewsTurnsTheShortWayAndEndsExactly() {
        var from = OrbitCamera()
        from.azimuth = 170 * .pi / 180
        var to = from
        to.azimuth = -170 * .pi / 180
        to.distance = from.distance * 4
        to.isOrthographic = true
        let half = OrbitCamera.between(from, to, share: 0.5)
        #expect(abs(half.azimuth - .pi) < 1e-4)
        #expect(abs(half.distance - from.distance * 2) < 1e-2)
        #expect(half.orthography == 0.5)
        #expect(OrbitCamera.between(from, to, share: 1) == to)
    }

    /// Between the projections, what is level with the target stays where it was.
    @Test func theTargetKeepsItsSizeWhileTheProjectionChanges() {
        var camera = OrbitCamera()
        let point = camera.target + camera.right * 10 + camera.up * 5
        let places = [Float(0), 0.3, 0.7, 1].map { orthography -> SIMD2<Float> in
            camera.orthography = orthography
            let clip =
                camera.projectionMatrix(aspect: 1.5, reach: 500) * camera.viewMatrix
                * SIMD4(point.x, point.y, point.z, 1)
            return SIMD2(clip.x, clip.y) / clip.w
        }
        for place in places { #expect(simd_distance(place, places[0]) < 1e-4) }
    }
}

/// Draws real renders off screen. Images are kept with
/// TEST_RUNNER_SCADIFIER_SNAPSHOTS=name.
@Suite(.quick(.seconds(5)))
@MainActor
struct SceneRendererTests {
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func drawsTheSampleDocument(_ appearanceName: NSAppearance.Name) async throws {
        let backend = OpenSCADBackend(
            executable: try #require(CompilerLocator.locate(preferred: nil, environment: [:]))
        )
        let model = try await backend.render(source: SampleDocument.text, directory: nil)
        let renderer = try #require(SceneRenderer())
        renderer.show(model.mesh)
        var camera = OrbitCamera()
        camera.fit(center: model.mesh.center, radius: model.mesh.radius, aspect: 1.2)
        let appearance = try #require(NSAppearance(named: appearanceName))
        let image = try #require(
            renderer.image(
                size: CGSize(width: 720, height: 600),
                camera: camera,
                showsGrid: true,
                appearance: appearance
            )
        )

        // The middle shows the model, the corner only background.
        let data = try #require(image.dataProvider?.data as Data?)
        func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(data[(y * 720 + x) * 4..<(y * 720 + x) * 4 + 3]) }
        var distinct = Set<[UInt8]>()
        for y in stride(from: 150, to: 450, by: 10) {
            for x in stride(from: 180, to: 540, by: 10) { distinct.insert(pixel(x, y)) }
        }
        #expect(distinct.count > 10)

        if let name = ProcessInfo.processInfo.environment["SCADIFIER_SNAPSHOTS"] {
            let url = FileManager.default.temporaryDirectory
                .appending(path: "\(name)-viewer-\(appearanceName == .aqua ? "light" : "dark").png")
            let destination = try #require(
                CGImageDestinationCreateWithURL(
                    url as CFURL,
                    UTType.png.identifier as CFString,
                    1,
                    nil
                )
            )
            CGImageDestinationAddImage(destination, image, nil)
            CGImageDestinationFinalize(destination)
        }
    }
}

/// Feeds the 3D view real events.
@Suite(.quick(.seconds(3)))
@MainActor
struct ModelViewTests {
    private func event(
        _ type: NSEvent.EventType,
        _ x: CGFloat,
        _ y: CGFloat,
        _ flags: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type,
                location: NSPoint(x: x, y: y),
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            )
        )
    }

    @Test func draggingTurnsAndOptionDraggingMoves() throws {
        let view = ModelView(renderer: try #require(SceneRenderer()))
        let start = view.camera

        view.mouseDown(with: try event(.leftMouseDown, 100, 100))
        view.mouseDragged(with: try event(.leftMouseDragged, 150, 60))  // right and down
        #expect(view.camera.azimuth < start.azimuth)
        #expect(view.camera.elevation > start.elevation)
        #expect(view.camera.target == start.target)

        let turned = view.camera
        view.mouseDown(with: try event(.leftMouseDown, 100, 100))
        view.mouseDragged(with: try event(.leftMouseDragged, 150, 100, .option))
        #expect(view.camera.azimuth == turned.azimuth)
        #expect(view.camera.target != turned.target)
    }

    @Test func framesTheFirstModelAndThenLeavesTheViewAlone() throws {
        let view = ModelView(renderer: try #require(SceneRenderer()))
        func mesh(_ size: Int) throws -> Mesh {
            try OFFParser.parse(Data("OFF 3 1 0\n0 0 0\n\(size) 0 0\n0 \(size) 0\n3 0 1 2\n".utf8))
        }
        view.show(try mesh(10))
        let framed = view.camera
        #expect(framed.target == SIMD3(5, 5, 0))
        view.show(try mesh(40))
        #expect(view.camera == framed)
        view.fit()
        #expect(view.camera.target == SIMD3(20, 20, 0))
    }
}
