import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct LineIndexTests {
    @Test func incrementalEditsMatchARebuild() {
        var text = "a\nbb\n\ncccc\n"
        var index = LineIndex(text.utf16)
        var generator = SeededGenerator(seed: 7)
        let pieces = ["", "x", "\n", "yy\nz", "\n\n", "😀"]
        for _ in 0..<2_000 {
            let units = Array(text.utf16)
            let location = Int.random(in: 0...units.count, using: &generator)
            let length = Int.random(in: 0...min(5, units.count - location), using: &generator)
            let piece = pieces.randomElement(using: &generator)!
            let range = NSRange(location: location, length: length)
            text = (text as NSString).replacingCharacters(in: range, with: piece)
            index.replace(range, with: piece.utf16)
            #expect(index == LineIndex(text.utf16))
            // Splitting a surrogate pair would corrupt the test's own string.
            if text.contains("\u{FFFD}") {
                text = ""
                index = LineIndex()
            }
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
