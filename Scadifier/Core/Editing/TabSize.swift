/// How many columns one level of indentation takes, for typing and for showing tabs.
nonisolated enum TabSize {
    static let standard = 2
    static let range = 1...8

    /// The spaces typed for one level.
    static func unit(_ size: Int) -> String {
        String(repeating: " ", count: min(range.upperBound, max(range.lowerBound, size)))
    }
}
