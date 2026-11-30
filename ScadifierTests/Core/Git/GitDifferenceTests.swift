import Foundation
import Testing

@testable import Scadifier

/// The middle view of a visual comparison, built by the bundled OpenSCAD.
@Suite(.quick(.seconds(60)))
struct GitDifferenceTests {
    private let directory = FileManager.default.temporaryDirectory

    private func difference(_ before: String?, _ after: String?) async throws -> OpenSCADBackend.Difference {
        let url = try #require(CompilerLocator.locate(preferred: nil))
        return try await OpenSCADBackend(executable: url).difference(
            before: before.map { (source: $0, directory: directory) },
            after: after.map { (source: $0, directory: directory) }
        )
    }

    private func red(_ mesh: Mesh) -> [Mesh.Vertex] {
        mesh.vertices.filter { $0.color == OFFParser.color(229, 72, 77, 255) }
    }

    @Test func isAllGrayForTheSameSolidWrittenDifferently() async throws {
        let result = try await difference(
            "cube(10);",
            "// the same\nsize = 10;\ncolor(\"blue\") cube([size, size, size]);"
        )
        #expect(result.isSame)
        #expect(!result.mesh.isEmpty)
        #expect(red(result.mesh).isEmpty)
    }

    @Test func reddensWhatWasAdded() async throws {
        let result = try await difference("cube(10);", "cube([15, 10, 10]);")
        #expect(!result.isSame)
        let changed = red(result.mesh)
        #expect(!changed.isEmpty)
        #expect(changed.allSatisfy { $0.x >= 9.999 && $0.x <= 15.001 })
        #expect(result.mesh.vertices.count > changed.count)
        #expect(result.mesh.maximum.x == 15)
    }

    /// A hole drilled shows as the material that went.
    @Test func reddensWhatWasRemoved() async throws {
        let result = try await difference(
            "cube(10);",
            "difference() { cube(10); translate([4, 4, -1]) cube([2, 2, 12]); }"
        )
        let changed = red(result.mesh)
        #expect(!changed.isEmpty)
        #expect(changed.allSatisfy { $0.x >= 3.999 && $0.x <= 6.001 })
    }

    @Test func reddensAllOfWhatOnlyOneSideHas() async throws {
        for pair in [(nil, "cube(5);"), ("cube(5);", nil), ("x = 1;", "cube(5);")] as [(String?, String?)] {
            let result = try await difference(pair.0, pair.1)
            #expect(!result.mesh.isEmpty)
            #expect(red(result.mesh).count == result.mesh.vertices.count)
        }
        let nothing = try await difference(nil, nil)
        #expect(nothing.isSame)
        #expect(nothing.mesh.isEmpty)
    }

    @Test func saysWhatItCannotCompare() async throws {
        await #expect(throws: (any Error).self) { try await difference("square(5);", "square(6);") }
        await #expect(throws: (any Error).self) { try await difference("cube(;", "cube(5);") }
    }
}
