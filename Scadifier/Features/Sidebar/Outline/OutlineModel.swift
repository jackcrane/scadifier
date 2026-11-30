import Foundation

/// What the outline panel shows: the editor's structure, where its caret is, and
/// what the user has opened or searched for.
@Observable
final class OutlineModel {
    struct Row: Identifiable, Equatable {
        var item: OutlineItem
        var depth: Int
        var isExpanded: Bool
        var id: String { item.id }
    }

    /// `nil` until the first parse, so an empty state never flashes at launch.
    private(set) var items: [OutlineItem]?
    private(set) var caret = 0
    /// The text holds nothing at all, so an example may be offered.
    private(set) var isDocumentBlank = false
    var filter = ""
    private(set) var expanded: Set<String> = []

    /// Moves the editor to an item. Set by the editor.
    @ObservationIgnored var onJump: (OutlineItem) -> Void = { _ in }
    @ObservationIgnored var onInsertExample: () -> Void = {}

    func update(items new: [OutlineItem], isDocumentBlank blank: Bool) {
        if items != new { items = new }
        if isDocumentBlank != blank { isDocumentBlank = blank }
    }

    func update(caret new: Int) {
        if caret != new { caret = new }
    }

    private var query: String { filter.trimmingCharacters(in: .whitespaces) }

    /// The visible entries, top to bottom. While filtering, everything found is open.
    var rows: [Row] { rows(of: items ?? []) }

    /// The same for entries kept elsewhere.
    func rows(of all: [OutlineItem]) -> [Row] {
        var result: [Row] = []
        let searching = !query.isEmpty
        func add(_ items: [OutlineItem], depth: Int) {
            for item in items {
                let open = !item.children.isEmpty && (searching || expanded.contains(item.id))
                result.append(Row(item: item, depth: depth, isExpanded: open))
                if open { add(item.children, depth: depth + 1) }
            }
        }
        add(searching ? all.matching(query) : all, depth: 0)
        return result
    }

    /// The row for where the caret is: the deepest one on show that holds it.
    var currentID: String? {
        let path = (items ?? []).path(to: caret)
        let visible = Set(rows.map(\.id))
        return path.last { visible.contains($0.id) }?.id
    }

    func expand(_ ids: [String]) {
        if !expanded.isSuperset(of: ids) { expanded.formUnion(ids) }
    }

    func toggle(_ item: OutlineItem) {
        if expanded.remove(item.id) == nil { expanded.insert(item.id) }
    }

    /// Option-clicking a disclosure opens or closes everything under it, as in Xcode.
    func toggleAll(under item: OutlineItem) {
        var ids: [String] = []
        func gather(_ item: OutlineItem) {
            if !item.children.isEmpty { ids.append(item.id) }
            item.children.forEach(gather)
        }
        gather(item)
        if expanded.contains(item.id) {
            expanded.subtract(ids)
        } else {
            expanded.formUnion(ids)
        }
    }

    func jump(to item: OutlineItem) {
        onJump(item)
    }
}
