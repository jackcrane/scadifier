import Foundation
import Testing
import simd

@testable import Scadifier

struct OFFParserTests {
    @Test func readsFacesAndTheirColors() throws {
        let off = """
            OFF
            5 3 0
            0 0 0
            1 0 0
            1 1 0
            0 1 0
            0 0 2.5e0
            4 0 1 2 3
            3 0 1 4 255 0 0
            3 1 2 4 0 0 255 102
            """
        let mesh = try OFFParser.parse(Data(off.utf8))
        #expect(mesh.triangleCount == 4)  // the square becomes two
        #expect(mesh.opaqueVertexCount == 9)
        #expect(mesh.vertices[0].color == OFFParser.defaultColor)
        #expect(mesh.vertices[6].color == OFFParser.color(255, 0, 0, 255))
        #expect(mesh.vertices[9].alpha == 102)
        #expect(mesh.size == SIMD3(1, 1, 2.5))
        #expect(mesh.vertices[0].normal == SIMD3(0, 0, 1))
    }

    @Test func readsCountsOnTheHeaderLine() throws {
        let mesh = try OFFParser.parse(Data("OFF 3 1 0\n0 0 0\n1 0 0\n0 1 0\n3 0 1 2\n".utf8))
        #expect(mesh.triangleCount == 1)
    }

    @Test(arguments: [
        "", "STL", "OFF\n3 1 0\n0 0 0\n", "OFF\n1 1 0\n0 0 0\n3 0 1 2\n",
        "OFF\n999999999 1 0\n",
    ])
    func rejectsBrokenInput(_ text: String) {
        #expect(throws: (any Error).self) { try OFFParser.parse(Data(text.utf8)) }
    }
}

struct TriangulatorTests {
    private func area(_ corners: [SIMD3<Float>]) -> Float {
        Triangulator.triangles(of: corners).reduce(0) { total, t in
            total + simd_length(simd_cross(corners[t.1] - corners[t.0], corners[t.2] - corners[t.0])) / 2
        }
    }

    @Test func splitsAConcaveOutlineWithoutOverlap() {
        // An L: 4 + 2 = 6, in either direction.
        let outline: [SIMD3<Float>] = [
            SIMD3(0, 0, 0), SIMD3(3, 0, 0), SIMD3(3, 1, 0), SIMD3(2, 1, 0), SIMD3(1, 1, 0),
            SIMD3(1, 3, 0), SIMD3(0, 3, 0),
        ]
        #expect(abs(area(outline) - 5) < 1e-4)
        #expect(abs(area(outline.reversed()) - 5) < 1e-4)
        #expect(Triangulator.triangles(of: outline).count == outline.count - 2)
    }
}

/// Renders with the real compiler bundled with the app.
struct ModelRenderTests {
    private var backend: OpenSCADBackend {
        OpenSCADBackend(executable: CompilerLocator.locate(preferred: nil, environment: [:])!)
    }

    @Test func rendersColorsAndEcho() async throws {
        let model = try await backend.render(
            source: "cube(10); color(\"red\", 0.5) translate([20,0,0]) cube(4); echo(\"hi\");",
            directory: nil
        )
        #expect(model.mesh.size == SIMD3(24, 10, 10))
        #expect(model.mesh.vertices.last?.color == OFFParser.color(255, 0, 0, 127))
        #expect(model.mesh.opaqueVertexCount == 36)
        #expect(model.messages == ["ECHO: \"hi\""])
        #expect(!model.isFlat)
    }

    @Test func rendersTwoDimensionalProgramsAsASlab() async throws {
        let model = try await backend.render(
            source: "s = 8; difference() { square(s); translate([2,2]) circle(1); }",
            directory: nil
        )
        #expect(model.isFlat)
        #expect(model.mesh.size.x == 8)
        #expect(model.mesh.size.z < 0.02)
    }

    @Test func anEmptyProgramGivesAnEmptyModel() async throws {
        let model = try await backend.render(source: "x = 1;", directory: nil)
        #expect(model.mesh.isEmpty)
    }

    @Test func aBrokenProgramReportsTheError() async {
        await #expect {
            try await backend.render(source: "cube(", directory: nil)
        } throws: {
            let message = ($0 as? CompilerFailure)?.errorDescription ?? ""
            return message.hasPrefix("ERROR:") && message.contains(", line ")
                && !message.contains("stdin")
        }
    }

    @Test func cancellationStopsALongRender() async throws {
        let source = "for (i = [0:3000]) translate([i % 50, i / 50, 0]) sphere(1, $fn = 60);"
        let task = Task { try await backend.render(source: source, directory: nil) }
        try await Task.sleep(for: .milliseconds(200))
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(3))
    }
}
