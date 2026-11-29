import Foundation
import Testing
import simd

@testable import Scadifier

/// The triangles of a box, facing out of it, or into it to make a cavity.
nonisolated private func box(
    _ low: SIMD3<Float>,
    _ high: SIMD3<Float>,
    isCavity: Bool = false
) -> [Mesh.Vertex] {
    var vertices: [Mesh.Vertex] = []
    for axis in 0..<3 {
        let (u, v) = ((axis + 1) % 3, (axis + 2) % 3)
        for isHigh in [false, true] {
            var corners = [(false, false), (true, false), (true, true), (false, true)].map { i, j in
                var corner = SIMD3<Float>()
                corner[axis] = isHigh ? high[axis] : low[axis]
                corner[u] = i ? high[u] : low[u]
                corner[v] = j ? high[v] : low[v]
                return corner
            }
            // Counterclockwise seen from the side the face looks toward.
            if isHigh == isCavity { corners.reverse() }
            var normal = SIMD3<Float>()
            normal[axis] = isHigh == isCavity ? -1 : 1
            for number in [0, 1, 2, 0, 2, 3] {
                let p = corners[number]
                vertices.append(
                    Mesh.Vertex(
                        x: p.x,
                        y: p.y,
                        z: p.z,
                        nx: normal.x,
                        ny: normal.y,
                        nz: normal.z,
                        color: .max
                    )
                )
            }
        }
    }
    return vertices
}

private func measure(_ vertices: [Mesh.Vertex]) async throws -> ThicknessGrid {
    try await ThicknessGrid.measure(Mesh(opaque: vertices, translucent: []))
}

/// Within a cube of what it should be, which is as fine as the grid can tell.
private func expect(
    _ grid: ThicknessGrid,
    at point: SIMD3<Float>,
    reads expected: Float,
    sourceLocation: SourceLocation = #_sourceLocation
) throws {
    let thickness = try #require(grid.thickness(at: point), sourceLocation: sourceLocation)
    #expect(
        abs(thickness - expected) <= grid.cellSize * 1.001,
        "read \(thickness), expected \(expected), cube \(grid.cellSize)",
        sourceLocation: sourceLocation
    )
}

/// Builds a box whatever the program says.
private struct StubBox: ModelBackend {
    @concurrent
    func render(source: String, directory: URL?) async throws -> RenderedModel {
        RenderedModel(mesh: Mesh(opaque: box([0, 0, 0], [10, 10, 4]), translucent: []))
    }
}

@Suite(.quick(.seconds(20)))
struct ThicknessTests {
    @Test func aPlateReadsItsThicknessOnBothFacesAndWithin() async throws {
        let grid = try await measure(box([0, 0, 0], [20, 20, 2]))
        for height: Float in [0, 0.5, 1, 1.5, 2] {
            try expect(grid, at: [10, 10, height], reads: 2)
        }
    }

    @Test func aHollowBoxReadsItsWall() async throws {
        let grid = try await measure(
            box([0, 0, 0], [20, 20, 20]) + box([3, 3, 3], [17, 17, 17], isCavity: true)
        )
        for point: SIMD3<Float> in [[0, 10, 10], [3, 10, 10], [10, 10, 20], [10, 18.5, 10]] {
            try expect(grid, at: point, reads: 3)
        }
        // The middle of the cavity is not part of the model.
        #expect(grid.thickness(at: [10, 10, 10]) == nil)
    }

    @Test func thinAndThickPartsReadDifferently() async throws {
        let grid = try await measure(box([0, 0, 0], [10, 10, 2]) + box([12, 0, 0], [22, 10, 8]))
        try expect(grid, at: [5, 5, 2], reads: 2)
        try expect(grid, at: [17, 5, 8], reads: 8)
        #expect(abs(grid.maximumThickness - 8) <= grid.cellSize * 1.001)
    }

    /// Only small spheres reach into a sharp corner, so reading a point alone would
    /// say thinner than the part is. Reading across the wall does not, whether from
    /// the surface or from a cut through the same place.
    @Test func surfacesAndCutsNearSharpEdgesReadTheWallBehindThem() async throws {
        let grid = try await measure(box([0, 0, 0], [10, 10, 10]))
        // On the surface beside an edge, and just inside it on a cut.
        let readings = [
            grid.thickness(at: [0.2, 5, 0], inward: [0, 0, 1]),
            grid.thickness(at: [0.2, 5, 0.05]),
            grid.thickness(at: [0.2, 5, 5]),
        ]
        for reading in readings {
            let thickness = try #require(reading)
            #expect(abs(thickness - 10) <= grid.cellSize * 1.001, "read \(thickness)")
        }
    }

    /// A cut face through a part reads what the surface beside it does.
    @Test func aCutFaceReadsLikeTheSurfaceBesideIt() async throws {
        let grid = try await measure(box([0, 0, 0], [10, 10, 2]) + box([0, 0, 5], [10, 10, 13]))
        for height: Float in [0.3, 1.7, 5.4, 9, 12.6] {
            // Just inside the side at x = 0, against that side.
            let surface = try #require(grid.thickness(at: [0, 5, height], inward: [1, 0, 0]))
            let cut = try #require(grid.thickness(at: [0.05, 5, height], cut: [1, 0, 0]))
            #expect(abs(cut - surface) <= grid.cellSize / 2, "cut \(cut), side \(surface) at \(height)")
        }
    }

    /// A wall that widens along its length must be read across, not along into the
    /// thick end.
    @Test func aCutThroughATaperingWallReadsItsWidthThere() async throws {
        // A wedge, 1 wide at one end and 7 at the other, 30 long and 20 high.
        var vertices = box([0, 0, 0], [30, 1, 20])
        for number in vertices.indices where vertices[number].y == 1 {
            vertices[number].y = 1 + vertices[number].x / 5
        }
        let grid = try await measure(vertices)
        for x: Float in [8, 12, 16] {
            let width = 1 + x / 5
            for part: Float in [0.3, 0.5, 0.7] {
                let thickness = try #require(grid.thickness(at: [x, width * part, 10]))
                #expect(abs(thickness - width) < 1.2, "read \(thickness) at \(x), width \(width)")
            }
        }
    }

    /// Straight through the face of this cut runs down the fin into the block.
    @Test func aCutAcrossAFinDoesNotReadTheBlockUnderIt() async throws {
        // A fin 2 thick standing on a block 8 tall, sharing the face between them.
        let block = box([0, 0, 0], [20, 20, 8])
        let fin = box([9, 0, 8], [11, 20, 20])
        let grid = try await measure(block + fin)
        let thickness = try #require(grid.thickness(at: [9.5, 10, 16], cut: [0, 0, 1]))
        #expect(abs(thickness - 2) <= grid.cellSize * 1.5, "read \(thickness)")
    }

    /// Looking inward stops at the far side, so a thick part across a gap does not
    /// make a thin wall read thick.
    @Test func lookingIntoAThinWallStopsAtItsFarSide() async throws {
        let grid = try await measure(box([0, 0, 0], [10, 10, 2]) + box([0, 0, 5], [10, 10, 13]))
        let thin = try #require(grid.thickness(at: [5, 5, 0], inward: [0, 0, 1]))
        #expect(abs(thin - 2) <= grid.cellSize * 1.001, "read \(thin)")
        let thick = try #require(grid.thickness(at: [5, 5, 13], inward: [0, 0, -1]))
        #expect(abs(thick - 8) <= grid.cellSize * 1.001, "read \(thick)")
    }

    /// Walls thinner than a cube, which hardly any cube lands in.
    @Test func wallsThinnerThanACubeAreMeasuredByRay() async throws {
        let grid = try await measure(
            box([0, 0, 0], [40, 40, 40]) + box([0.5, 0.5, 0.5], [39.5, 39.5, 39.5], isCavity: true)
        )
        #expect(grid.cellSize > 0.5)
        let walls: [(point: SIMD3<Float>, inward: SIMD3<Float>)] = [
            ([0, 20, 20], [1, 0, 0]), ([20, 20, 40], [0, 0, -1]), ([20, 0.5, 20], [0, -1, 0]),
        ]
        for wall in walls {
            let thickness = try #require(grid.thickness(at: wall.point, inward: wall.inward))
            #expect(abs(thickness - 0.5) < 1e-3, "read \(thickness) at \(wall.point)")
        }
        // And on the face of a cut through one.
        let cut = try #require(grid.thickness(at: [0.25, 20.2, 20.3]))
        #expect(abs(cut - 0.5) < 1e-3, "read \(cut) on a cut face")
        #expect(abs(grid.maximumThickness - 0.5) < grid.cellSize * 3)
    }

    @Test func aSolidBlockHasNoThinWallsBesideItsEdges() async throws {
        let grid = try await measure(box([0, 0, 0], [10, 10, 10]))
        #expect(grid.thin.count == grid.pieces.count)
        #expect(grid.thin.allSatisfy { $0 == grid.thinLimit })
    }

    /// Neighbors must split a shared side alike, or the surface would have gaps.
    @Test func theSurfaceIsCutIntoSmallPiecesThatStillMeet() {
        let pieces = ThicknessGrid.pieces(of: box([0, 0, 0], [7, 3, 0.4]), width: 0.5)
        var sides: [[SIMD3<Float>]: Int] = [:]
        var area: Float = 0
        for start in stride(from: 0, to: pieces.count, by: 3) {
            let corners = (0..<3).map { pieces[start + $0].position }
            area += simd_length(simd_cross(corners[1] - corners[0], corners[2] - corners[0])) / 2
            for number in 0..<3 {
                let (a, b) = (corners[number], corners[(number + 1) % 3])
                #expect(simd_distance(a, b) <= 0.5001)
                let side = (a.x, a.y, a.z) < (b.x, b.y, b.z) ? [a, b] : [b, a]
                sides[side, default: 0] += 1
            }
        }
        #expect(abs(area - 2 * (7 * 3 + 7 * 0.4 + 3 * 0.4)) < 1e-2)
        // Every side of a closed surface belongs to exactly two triangles.
        #expect(sides.values.allSatisfy { $0 == 2 })
    }

    @Test func aFinerGridReadsCloser() async throws {
        let mesh = Mesh(opaque: box([0, 0, 0], [10, 10, 10]), translucent: [])
        let coarse = try await ThicknessGrid.measure(mesh, points: 1_000)
        let fine = try await ThicknessGrid.measure(mesh, points: 100_000, after: coarse)
        #expect(fine.cellSize < coarse.cellSize / 4)
        try expect(coarse, at: [5, 5, 5], reads: 10)
        try expect(fine, at: [5, 5, 5], reads: 10)
    }

    @Test @MainActor func refiningEndsOnTheFinestLevel() async throws {
        let model = WallThicknessModel()
        await model.run(source: "", backend: StubBox(), levels: [100, 1_000, 10_000])
        let grid = try #require(model.grid)
        #expect(grid.cellSize < 0.5)
        #expect(model.refinement == nil)
    }

    @Test func aRaySeesTheSurfaceOrTheFaceOfTheCut() async throws {
        let grid = try await measure(box([0, 0, 0], [20, 20, 2]))
        let origin = SIMD3<Float>(10, 10, 50)
        let down = SIMD3<Float>(0, 0, -1)
        func height(_ section: SectionCut?) -> Float? {
            grid.visiblePoint(from: origin, along: down, section: section)?.position.z
        }
        #expect(height(nil) == 2)
        var cut = SectionCut(axis: .z, position: 1)
        #expect(height(cut) == 1)
        cut.isSliceOnly = true
        #expect(height(cut) == 1)
        // Keeping the top, the surface comes before the cut.
        cut = SectionCut(axis: .z, position: 1, isFlipped: true)
        #expect(height(cut) == 2)
    }

    @Test func aRayThroughACutCavityReachesItsFloor() async throws {
        let grid = try await measure(
            box([0, 0, 0], [20, 20, 20]) + box([3, 3, 3], [17, 17, 17], isCavity: true)
        )
        let origin = SIMD3<Float>(10.1, 10.3, 50)
        let down = SIMD3<Float>(0, 0, -1)
        var cut = SectionCut(axis: .z, position: 10)
        let seen = grid.visiblePoint(from: origin, along: down, section: cut)
        #expect(abs((seen?.position.z ?? 0) - 3) < 1e-4)
        // The floor faces up, so the wall under it is downward.
        #expect(simd_distance(seen?.inward ?? .zero, [0, 0, -1]) < 1e-5)
        // The slice there is only a ring, and this looks through the middle of it.
        cut.isSliceOnly = true
        #expect(grid.visiblePoint(from: origin, along: down, section: cut) == nil)
    }

    @Test(arguments: [false, true])
    func aLineOfSightMatchesWhatIsDrawn(isOrthographic: Bool) {
        var camera = OrbitCamera()
        camera.isOrthographic = isOrthographic
        let through = SIMD2<Float>(0.4, -0.6)
        let ray = camera.ray(through: through, aspect: 1.5, reach: 500)
        let point = ray.origin + ray.direction * (isOrthographic ? 480 : 120)
        let clip =
            camera.projectionMatrix(aspect: 1.5, reach: 500) * camera.viewMatrix
            * SIMD4(point.x, point.y, point.z, 1)
        #expect(abs(clip.x / clip.w - through.x) < 1e-3)
        #expect(abs(clip.y / clip.w - through.y) < 1e-3)
    }
}
