import Foundation
import simd

/// Reads the OFF text OpenSCAD exports, where a face may end in its color:
///
///     OFF
///     8 6 0
///     0 0 0
///     ...
///     4 0 1 2 3 255 0 0 102
nonisolated enum OFFParser {
    struct Malformed: Error, LocalizedError {
        var errorDescription: String? { "The compiler produced a mesh that could not be read." }
    }

    /// OpenSCAD's own default face color, for faces that name none.
    static let defaultColor = color(249, 215, 44, 255)

    /// OpenSCAD's color for what `#` marks.
    static let highlightColor = color(255, 81, 81, 128)
    /// And for what `%` marks.
    static let backgroundColor = color(150, 150, 150, 96)

    static func color(_ r: Int, _ g: Int, _ b: Int, _ a: Int) -> UInt32 {
        func byte(_ value: Int) -> UInt32 { UInt32(min(255, max(0, value))) }
        return byte(r) | byte(g) << 8 | byte(b) << 16 | byte(a) << 24
    }

    /// Large models run to millions of numbers, so this scans bytes directly.
    static func parse(_ data: Data) throws -> Mesh {
        var bytes = [UInt8](data)
        bytes.append(0)  // `strtod` needs a terminator
        return try bytes.withUnsafeBufferPointer { try parse($0) }
    }

    private static func parse(_ bytes: UnsafeBufferPointer<UInt8>) throws -> Mesh {
        var scanner = Scanner(bytes: bytes)
        guard scanner.keyword("OFF") else { throw Malformed() }
        let vertexCount = try scanner.count()
        let faceCount = try scanner.count()
        _ = try scanner.count()  // edges, unused

        var points: [SIMD3<Float>] = []
        points.reserveCapacity(vertexCount)
        for _ in 0..<vertexCount {
            scanner.skipBlankLines()
            points.append(SIMD3(try scanner.number(), try scanner.number(), try scanner.number()))
        }

        var opaque: [Mesh.Vertex] = []
        var translucent: [Mesh.Vertex] = []
        opaque.reserveCapacity(faceCount * 3)
        var corners: [SIMD3<Float>] = []
        for face in 0..<faceCount {
            if face % 4096 == 0 { try Task.checkCancellation() }
            scanner.skipBlankLines()
            let sides = try scanner.count()
            corners.removeAll(keepingCapacity: true)
            for _ in 0..<sides {
                let index = try scanner.count()
                guard index < points.count else { throw Malformed() }
                corners.append(points[index])
            }
            var rgba = defaultColor
            if scanner.hasMoreOnLine() {
                let r = try scanner.count()
                let g = try scanner.count()
                let b = try scanner.count()
                let a = scanner.hasMoreOnLine() ? try scanner.count() : 255
                rgba = color(r, g, b, a)
            }
            scanner.skipLine()

            for triangle in Triangulator.triangles(of: corners) {
                let (a, b, c) = (corners[triangle.0], corners[triangle.1], corners[triangle.2])
                let cross = simd_cross(b - a, c - a)
                let length = simd_length(cross)
                guard length > 0 else { continue }
                let n = cross / length
                for p in [a, b, c] {
                    let vertex = Mesh.Vertex(
                        x: p.x,
                        y: p.y,
                        z: p.z,
                        nx: n.x,
                        ny: n.y,
                        nz: n.z,
                        color: rgba
                    )
                    if rgba >> 24 == 255 { opaque.append(vertex) } else { translucent.append(vertex) }
                }
            }
        }
        return Mesh(opaque: opaque, translucent: translucent)
    }

    private struct Scanner {
        let bytes: UnsafeBufferPointer<UInt8>
        var index = 0

        private var current: UInt8 { index < bytes.count ? bytes[index] : 0 }

        private mutating func skipSpaces() {
            while current == 0x20 || current == 0x09 || current == 0x0D { index += 1 }
        }

        mutating func skipLine() {
            while current != 0x0A, current != 0 { index += 1 }
            if current == 0x0A { index += 1 }
        }

        /// Also skips `#` comments.
        mutating func skipBlankLines() {
            while true {
                skipSpaces()
                guard current == 0x0A || current == UInt8(ascii: "#") else { return }
                skipLine()
            }
        }

        mutating func hasMoreOnLine() -> Bool {
            skipSpaces()
            return current != 0x0A && current != 0 && current != UInt8(ascii: "#")
        }

        mutating func keyword(_ word: String) -> Bool {
            skipBlankLines()
            for byte in word.utf8 {
                guard current == byte else { return false }
                index += 1
            }
            return true
        }

        mutating func count() throws -> Int {
            skipBlankLines()
            var value = 0
            var digits = 0
            while current >= UInt8(ascii: "0"), current <= UInt8(ascii: "9"), digits < 10 {
                value = value * 10 + Int(current - UInt8(ascii: "0"))
                index += 1
                digits += 1
            }
            // The limit also bounds what the header can make us reserve. A color
            // component may exceed a tiny file's length, hence the floor.
            guard digits > 0, value <= max(bytes.count, 255) else { throw Malformed() }
            return value
        }

        mutating func number() throws -> Float {
            skipSpaces()
            guard let base = bytes.baseAddress, index < bytes.count - 1 else { throw Malformed() }
            let start = UnsafeRawPointer(base + index).assumingMemoryBound(to: CChar.self)
            // The app never calls `setlocale`, so this reads "." as the decimal point.
            var end: UnsafeMutablePointer<CChar>?
            let value = strtod(start, &end)
            guard let end else { throw Malformed() }
            let consumed = UnsafePointer(end) - start
            guard consumed > 0 else { throw Malformed() }
            index += consumed
            return Float(value)
        }
    }
}
