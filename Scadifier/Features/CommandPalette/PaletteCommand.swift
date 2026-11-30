import Foundation

/// One thing the command palette can do.
struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    /// Shown ahead of the title, and searched with it.
    let category: String
    /// Other words someone might type for it.
    var keywords = ""
    /// The menu's shortcut for the same thing, for show.
    var shortcut = ""
    /// The current choice, or something switched on.
    var isOn = false
    /// Left out until something is typed, for long lists of names.
    var isSearchOnly = false
    let run: () -> Void

    /// How well the command answers `query`, higher being better; `nil` if not at all.
    func score(for query: String) -> Int? {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return isSearchOnly ? nil : 0 }
        let title = title.lowercased()
        let titleWords = title.split(separator: " ")
        let everything = "\(category) \(title) \(keywords)".lowercased()
        var total = 0
        for word in words {
            if title.hasPrefix(word) {
                total += 5
            } else if titleWords.contains(where: { $0.hasPrefix(word) }) {
                total += 4
            } else if title.contains(word) {
                total += 3
            } else if everything.contains(word) {
                total += 2
            } else if Self.isSubsequence(word, of: title) {
                total += 1
            } else {
                return nil
            }
        }
        return total
    }

    /// The letters of `word` appear in `text` in order, as in "wlth" for "wall thickness".
    private static func isSubsequence(_ word: Substring, of text: String) -> Bool {
        var rest = text[...]
        for letter in word {
            guard let found = rest.firstIndex(of: letter) else { return false }
            rest = rest[rest.index(after: found)...]
        }
        return true
    }
}

extension [PaletteCommand] {
    /// Those that answer `query`, best first, otherwise in their own order.
    func matching(_ query: String) -> [PaletteCommand] {
        enumerated()
            .compactMap { index, command in command.score(for: query).map { (command, $0, index) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .map(\.0)
    }
}
