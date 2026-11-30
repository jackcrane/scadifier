import Foundation

/// A file or folder whose name is being typed in place.
struct Renaming: Equatable {
    enum Place: Equatable {
        case outline
        case tab(UUID)
    }

    var url: URL
    var place: Place
    /// What has been typed so far, kept here so a view made again does not lose it.
    var text: String

    init(url: URL, place: Place) {
        self.url = url
        self.place = place
        text = url.lastPathComponent
    }

    private var isFolder: Bool {
        url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }

    /// The name that `typed` asks for: a file stays a `.scad` file.
    func name(for typed: String) -> String {
        let name = typed.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isFolder, (name as NSString).pathExtension.lowercased() != "scad" else {
            return name
        }
        return name + ".scad"
    }

    /// Why `typed` cannot be the new name, or `nil` if it can.
    func problem(with typed: String) -> String? {
        let name = name(for: typed)
        if name.isEmpty { return String(localized: "Enter a name.") }
        if name.hasPrefix(".") || name.contains("/") || name.contains(":") {
            return String(localized: "A name can't start with a dot or contain “/” or “:”.")
        }
        // A change of capitals alone finds the file itself there.
        let old = url.lastPathComponent
        if name.lowercased() != old.lowercased(),
            FileManager.default.fileExists(atPath: url.deletingLastPathComponent().appending(path: name).path)
        {
            return String(localized: "“\(name)” already exists in this folder.")
        }
        return nil
    }
}
