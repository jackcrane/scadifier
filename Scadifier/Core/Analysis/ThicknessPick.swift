import simd

/// A point of the model seen from somewhere.
nonisolated struct VisiblePoint: Sendable, Equatable {
    var position: SIMD3<Float>
    /// Into the model from a point of its surface; `nil` on the face of a cut.
    var inward: SIMD3<Float>?
    /// Which way the face of a cut looks, for a point on one.
    var cut: SIMD3<Float>?
}

nonisolated extension ThicknessGrid {
    /// The point of the model a ray sees first, with the section view's cut taken
    /// into account. `nil` if it sees none.
    func visiblePoint(
        from origin: SIMD3<Float>,
        along ray: SIMD3<Float>,
        section: SectionCut?
    ) -> VisiblePoint? {
        let crossings = surface.crossings(from: origin, along: ray)
        func onSurface(_ crossing: Crossing) -> VisiblePoint {
            VisiblePoint(position: origin + ray * crossing.distance, inward: -crossing.normal)
        }
        guard let section else { return crossings.first.map(onSurface) }
        let plane = section.plane
        let normal = SIMD3(plane.x, plane.y, plane.z)
        let toward = simd_dot(normal, ray)
        // How far along the ray the cut is, and whether it is inside the model there.
        let cut = toward == 0 ? -1 : -(simd_dot(normal, origin) + plane.w) / toward
        let isOnFace =
            cut > 0 && crossings.reduce(0) { $1.distance > cut ? $0 + $1.direction : $0 } != 0

        let face = VisiblePoint(position: origin + ray * cut, inward: nil, cut: normal)
        if section.isSliceOnly {
            return isOnFace ? face : nil
        }
        // Looking into what was cut away, the face of the cut comes first.
        if isOnFace, toward > 0 { return face }
        return crossings.lazy
            .map(onSurface)
            .first { simd_dot(normal, $0.position) + plane.w >= 0 }
    }
}
