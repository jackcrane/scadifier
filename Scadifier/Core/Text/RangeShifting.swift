import Foundation

/// A single replacement in UTF-16 units: `range` of the old text became `newLength` units.
nonisolated struct TextEdit: Sendable, Equatable {
    var range: NSRange
    var newLength: Int

    var delta: Int { newLength - range.length }

    /// Where `other` ends up after this edit, or `nil` if the edit touched its inside.
    func shift(_ other: NSRange) -> NSRange? {
        if NSMaxRange(range) <= other.location {
            return NSRange(location: other.location + delta, length: other.length)
        }
        if range.location >= NSMaxRange(other) { return other }
        return nil
    }
}
