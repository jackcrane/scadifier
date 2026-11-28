import Foundation

/// UTF-16 offsets of every line start, kept current as the text is edited.
nonisolated struct LineIndex: Sendable, Equatable {
    private(set) var starts: [Int] = [0]
    private(set) var length = 0

    init() {}

    init(_ text: some Sequence<UInt16>) {
        replace(NSRange(location: 0, length: 0), with: text)
    }

    var lineCount: Int { starts.count }

    /// Zero-based line containing `offset`.
    func line(at offset: Int) -> Int {
        var low = 0
        var high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= offset { low = mid } else { high = mid - 1 }
        }
        return low
    }

    func start(ofLine line: Int) -> Int {
        starts[max(0, min(line, starts.count - 1))]
    }

    /// Range of a line, excluding its newline.
    func contentRange(ofLine line: Int) -> NSRange {
        let begin = start(ofLine: line)
        let end = line + 1 < starts.count ? starts[line + 1] - 1 : length
        return NSRange(location: begin, length: max(0, end - begin))
    }

    mutating func replace(_ range: NSRange, with replacement: some Sequence<UInt16>) {
        var inserted: [Int] = []
        var count = 0
        for unit in replacement {
            count += 1
            if unit == 0x0A { inserted.append(range.location + count) }
        }
        let delta = count - range.length
        // Line starts in (location, location + length] vanish with the replaced text.
        let first = line(at: range.location) + 1
        var last = first
        while last < starts.count, starts[last] <= NSMaxRange(range) { last += 1 }
        starts.replaceSubrange(first..<last, with: inserted)
        if delta != 0 {
            for index in (first + inserted.count)..<starts.count { starts[index] += delta }
        }
        length += delta
    }
}
