import simd

/// Triangles ready to draw, flat shaded: every triangle owns its three vertices.
nonisolated struct Mesh: Sendable, Equatable {
    struct Vertex: Sendable, Equatable {
        var x, y, z: Float
        var nx, ny, nz: Float
        /// RGBA, one byte each, red in the lowest.
        var color: UInt32

        var position: SIMD3<Float> { SIMD3(x, y, z) }
        var normal: SIMD3<Float> { SIMD3(nx, ny, nz) }
        var alpha: UInt32 { color >> 24 }
    }

    /// Opaque triangles first, then the see-through ones.
    var vertices: [Vertex] = []
    var opaqueVertexCount = 0
    /// For the styles that draw lines. Found here, off the main thread.
    private(set) var edges: [MeshEdges.Edge] = []
    /// What `#` and `%` mark, drawn see-through over the rest. Not part of the
    /// model, so it does not count towards its size unless there is nothing else.
    private(set) var overlay: [Vertex] = []
    var minimum = SIMD3<Float>(repeating: 0)
    var maximum = SIMD3<Float>(repeating: 0)

    var triangleCount: Int { vertices.count / 3 }
    var isEmpty: Bool { vertices.isEmpty && overlay.isEmpty }
    var size: SIMD3<Float> { maximum - minimum }
    var center: SIMD3<Float> { (minimum + maximum) / 2 }
    /// Radius of the sphere around the bounding box.
    var radius: Float { simd_length(size) / 2 }

    init() {}

    init(opaque: [Vertex], translucent: [Vertex]) {
        vertices = opaque + translucent
        opaqueVertexCount = opaque.count
        edges = MeshEdges.edges(of: vertices)
        bound(vertices)
    }

    mutating func addOverlay(_ added: [Vertex]) {
        overlay = added
        if vertices.isEmpty { bound(added) }
    }

    private mutating func bound(_ points: [Vertex]) {
        guard let first = points.first else { return }
        var low = first.position
        var high = first.position
        for vertex in points {
            low = simd_min(low, vertex.position)
            high = simd_max(high, vertex.position)
        }
        minimum = low
        maximum = high
    }
}
