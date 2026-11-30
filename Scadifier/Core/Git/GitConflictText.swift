import Foundation

/// A file with conflict markers, read into the stretches both sides agree on and
/// those they do not.
nonisolated struct GitConflictText: Sendable, Equatable {
    struct Block: Sendable, Equatable {
        /// The current branch's lines.
        var ours: [String] = []
        /// The lines being merged in.
        var theirs: [String] = []
    }

    enum Part: Sendable, Equatable {
        case common([String])
        case conflict(Block)
    }

    /// What is to stand where a block was.
    enum Choice: Sendable, Equatable {
        case ours
        case theirs
        /// Ours, then theirs.
        case both
        case custom(String)
    }

    var parts: [Part] = []

    var blocks: [Block] {
        parts.compactMap { if case .conflict(let block) = $0 { block } else { nil } }
    }

    init(_ text: String) {
        enum Side { case common, ours, base, theirs }
        var side = Side.common
        var common: [String] = []
        var block = Block()
        // The block being read, as written, in case it is never closed.
        var open: [String] = []
        // Not `split`, and carriage returns are kept, so the file goes back as it was.
        for line in text.components(separatedBy: "\n") {
            let bare = line.hasSuffix("\r") ? String(line.dropLast()) : line
            if side != .common { open.append(line) }
            if side == .common, bare.hasPrefix("<<<<<<< ") {
                block = Block()
                open = [line]
                side = .ours
            } else if side == .ours, bare.hasPrefix("||||||| ") {
                side = .base
            } else if side == .ours || side == .base, bare == "=======" {
                side = .theirs
            } else if side == .theirs, bare.hasPrefix(">>>>>>> ") {
                parts.append(.common(common))
                common = []
                parts.append(.conflict(block))
                side = .common
            } else {
                switch side {
                case .common: common.append(line)
                case .ours: block.ours.append(line)
                case .theirs: block.theirs.append(line)
                case .base: break
                }
            }
        }
        // Markers half edited away are only text: nothing of them may be lost.
        if side != .common { common += open }
        parts.append(.common(common))
    }

    /// The text with each block replaced as chosen, by its number. A block with no
    /// choice shows `unchosen`'s side.
    func resolved(_ choices: [Int: Choice], unchosen: Choice = .ours) -> String {
        var lines: [String] = []
        var number = 0
        for part in parts {
            switch part {
            case .common(let common): lines += common
            case .conflict(let block):
                switch choices[number] ?? unchosen {
                case .ours: lines += block.ours
                case .theirs: lines += block.theirs
                case .both: lines += block.ours + block.theirs
                case .custom(let text):
                    if !text.isEmpty { lines += text.components(separatedBy: "\n") }
                }
                number += 1
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The last lines before a block, to say where it is.
    func context(before number: Int, count: Int = 3) -> [String] {
        var seen = 0
        var previous: [String] = []
        for part in parts {
            switch part {
            case .common(let lines): previous = lines
            case .conflict:
                if seen == number { return Array(previous.suffix(count)) }
                seen += 1
                previous = []
            }
        }
        return []
    }
}
