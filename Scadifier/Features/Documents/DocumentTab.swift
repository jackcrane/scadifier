import Foundation
import Observation

/// One open file, or one not saved yet: its editor and the viewer that follows it.
@Observable
final class DocumentTab: Identifiable {
    let id = UUID()
    /// `nil` until saved.
    private(set) var url: URL?
    /// What conversations know this file by.
    private(set) var fileID: String
    /// The text differs from what was last read or written.
    private(set) var isEdited = false
    /// Which "Untitled" this is.
    let untitledNumber: Int

    /// The window's project folder, from which an unsaved file's paths start.
    @ObservationIgnored var projectRoot: URL? {
        didSet { updateDirectory() }
    }
    /// Something it reads was written while it was out of sight.
    @ObservationIgnored var isStale = false
    @ObservationIgnored private let initialText: String
    @ObservationIgnored private var savedText: String
    /// When the file was last changed, as of the last read or write.
    @ObservationIgnored private var savedDate: Date?
    /// Held open for the sandbox while the tab is.
    @ObservationIgnored private var accessed: URL?

    // Lazy: SwiftUI builds a new state value on every refresh and discards it.
    @ObservationIgnored private(set) lazy var editor: EditorController = {
        let editor = EditorController(text: initialText)
        editor.onTextChange = { [weak self] in
            self?.textChanged()
            self?.viewer.sourceChanged()
        }
        editor.onHighlightChange = { [weak self] in self?.viewer.sourceChanged() }
        editor.directory = directory
        editor.rootDirectory = projectRoot
        return editor
    }()

    @ObservationIgnored private(set) lazy var viewer: ViewerModel = {
        let viewer = ViewerModel()
        viewer.source = { [weak self] in self?.editor.text ?? "" }
        viewer.highlight = { [weak self] in self?.editor.addingHighlights(to: $0) ?? $0 }
        viewer.directory = directory
        return viewer
    }()

    /// A document not saved anywhere.
    init(text: String = "", untitledNumber: Int = 1) {
        initialText = text
        savedText = text
        fileID = FileIdentity.new()
        self.untitledNumber = untitledNumber
    }

    /// The file at `url`, read now.
    init(contentsOf url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            initialText = text
            savedText = text
        } catch {
            if accessed { url.stopAccessingSecurityScopedResource() }
            throw error
        }
        self.accessed = accessed ? url : nil
        self.url = url
        fileID = FileIdentity().id(for: url)
        savedDate = Self.modificationDate(of: url)
        untitledNumber = 1
    }

    var name: String {
        if let url { return url.lastPathComponent }
        return untitledNumber > 1
            ? String(localized: "Untitled \(untitledNumber)") : String(localized: "Untitled")
    }

    /// Where `include`, `use` and `import` paths in the text start.
    var directory: URL? { url?.deletingLastPathComponent() ?? projectRoot }

    /// Whether what it builds can change without its own text changing.
    var readsOtherFiles: Bool {
        editor.text.contains(/\b(include|use)\s*<|\b(import|surface)\s*\(/)
    }

    /// Checks and renders again, for a change in a file it reads.
    func rebuild() {
        isStale = false
        editor.recheck()
        viewer.invalidate()
    }

    private func updateDirectory() {
        editor.directory = directory
        editor.rootDirectory = projectRoot
        viewer.directory = directory
    }

    /// Untitled and untouched, so an opened file may take its place.
    var isDisposable: Bool { url == nil && !isEdited }

    /// Something else has written the file since it was last read or written here.
    var changedOnDisk: Bool {
        guard let url, let savedDate, let now = Self.modificationDate(of: url) else { return false }
        return now != savedDate
    }

    /// Reads the file again if something else has written it and there are no
    /// changes here to lose. `true` if the text is now different.
    func reloadIfChanged() -> Bool {
        // One with changes keeps them, and is asked about when it is saved.
        guard !isEdited, changedOnDisk, let url else { return false }
        let date = Self.modificationDate(of: url)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        savedDate = date
        guard !editor.matches(text) else { return false }
        // First, so that the new text does not count as an edit.
        savedText = text
        editor.reload(text)
        return true
    }

    func isFile(at other: URL) -> Bool {
        url.map { FileIdentity.path(of: $0) == FileIdentity.path(of: other) } ?? false
    }

    func save(to destination: URL) throws {
        let isSameFile = isFile(at: destination)
        let accessed = isSameFile ? false : destination.startAccessingSecurityScopedResource()
        // A copy of its own, which later typing cannot reach.
        let text = String(decoding: Data(editor.text.utf8), as: UTF8.self)
        do {
            try Data(text.utf8).write(to: destination, options: .atomic)
        } catch {
            if accessed { destination.stopAccessingSecurityScopedResource() }
            throw error
        }
        if !isSameFile {
            // A copy of a saved file is another file; a first save is the same one.
            if url != nil { fileID = FileIdentity.new() }
            FileIdentity().assign(fileID, to: destination)
            release()
            self.accessed = accessed ? destination : nil
        }
        url = destination
        savedText = text
        savedDate = Self.modificationDate(of: destination)
        isEdited = false
        updateDirectory()
    }

    /// Saves under another name and does away with the old one. It stays the same
    /// file, and keeps its conversations.
    func rename(to destination: URL) throws {
        guard let old = url, old.path != destination.path else { return try save(to: destination) }
        let identity = FileIdentity()
        // Only the capitals differ, on a disk that ignores them: both names are one file.
        if Self.isSameItem(old, destination) {
            guard Darwin.rename(old.path, destination.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            identity.forget(old)
            identity.assign(fileID, to: destination)
            url = destination
            return try save(to: destination)
        }
        let accessed = destination.startAccessingSecurityScopedResource()
        let text = String(decoding: Data(editor.text.utf8), as: UTF8.self)
        do {
            try Data(text.utf8).write(to: destination, options: .atomic)
        } catch {
            if accessed { destination.stopAccessingSecurityScopedResource() }
            throw error
        }
        identity.forget(old)
        identity.assign(fileID, to: destination)
        url = destination
        savedText = text
        savedDate = Self.modificationDate(of: destination)
        isEdited = false
        updateDirectory()
        // Last, so that there is never no copy. The old permission is needed for it.
        defer {
            release()
            self.accessed = accessed ? destination : nil
        }
        try FileManager.default.removeItem(at: old)
    }

    /// The file, or a folder above it, was renamed by this app.
    func relocate(to destination: URL) {
        release()
        url = destination
        savedDate = Self.modificationDate(of: destination)
        updateDirectory()
    }

    /// Takes new text that something other than typing made: `written` is what is
    /// now on disk, `buffer` what the editor is to hold. Either may be unchanged.
    func take(written: String?, buffer: String?) {
        if let written, let url {
            savedText = written
            savedDate = Self.modificationDate(of: url)
        }
        if let buffer { editor.reload(buffer) }
        textChanged()
    }

    /// Drops unsaved changes.
    func revertEdits() {
        guard isEdited else { return }
        editor.reload(savedText)
        textChanged()
    }

    /// Gives back the sandbox's permission, once the tab is closed.
    func release() {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
    }

    private func textChanged() {
        let edited = !editor.matches(savedText)
        if edited != isEdited { isEdited = edited }
    }

    private static func isSameItem(_ first: URL, _ second: URL) -> Bool {
        func item(_ url: URL) -> NSObject? {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? NSObject
        }
        return item(first).map { $0 == item(second) } ?? false
    }

    private static func modificationDate(of url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
