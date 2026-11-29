import Foundation
import Testing
import simd

@testable import Scadifier

@Suite(.quick(.seconds(5)))
struct MarkupTests {
    @Test func keepsStrokesInPlaceWhenThePaneIsResized() {
        let point = MarkupStroke.point(CGPoint(x: 300, y: 150), in: CGSize(width: 400, height: 200))
        let stroke = MarkupStroke(points: [point])
        // Same offset from the middle, in heights of the view.
        #expect(stroke.location(point, in: CGSize(width: 800, height: 200)) == CGPoint(x: 500, y: 150))
    }

    @Test func knowsALoopFromALine() {
        let circle: [SIMD2<Float>] = (0...20).map { index in
            let angle = Float(index) / 20 * 2 * Float.pi
            return SIMD2<Float>(cos(angle), sin(angle))
        }
        #expect(MarkupStroke(points: circle).isLoop)
        let line: [SIMD2<Float>] = (0...20).map { SIMD2<Float>(Float($0), 0) }
        #expect(!MarkupStroke(points: line).isLoop)
    }

    @Test func saysWhereOnTheModelAStrokeFalls() {
        // A square facing up, ten across, seen from straight above.
        let corners: [SIMD3<Float>] = [
            [-5, -5, 0], [5, -5, 0], [5, 5, 0], [-5, -5, 0], [5, 5, 0], [-5, 5, 0],
        ]
        let mesh = Mesh(
            opaque: corners.map { Mesh.Vertex(x: $0.x, y: $0.y, z: $0.z, nx: 0, ny: 0, nz: 1, color: .max) },
            translucent: []
        )
        var camera = OrbitCamera()
        camera.look(.top)
        camera.distance = 50
        let middle = MarkupStroke(points: [.zero])
        #expect(
            Markup.describe([middle], on: mesh, camera: camera, aspect: 1).contains("[0.0, 0.0, 0.0]")
        )
        let outside = MarkupStroke(points: [[0.45, 0.45]])
        #expect(
            Markup.describe([outside], on: mesh, camera: camera, aspect: 1).contains("does not cross")
        )
    }
}
