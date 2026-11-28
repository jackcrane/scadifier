import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Scadifier

@Suite(.quick(.seconds(30)))
@MainActor
struct SymbolPreviewTests {
    private var symbols: [Symbol] {
        (BuiltinSymbols.all + BuiltinOperators.modifiers.values.sorted { $0.name < $1.name })
            .filter { PreviewExamples.source(for: $0) != nil }
    }

    @Test func everyExampleBelongsToASymbol() {
        let count =
            PreviewExamples.modules.count + PreviewExamples.resolution.count
            + PreviewExamples.modifiers.count
        #expect(symbols.count == count)
        #expect(BuiltinOperators.operators["%"].flatMap(PreviewExamples.source) == nil)
    }

    /// Images are kept with TEST_RUNNER_SCADIFIER_SNAPSHOTS=name.
    @Test func everyExampleDrawsWithoutComplaint() async throws {
        let backend = try #require(CompilerAccess.backend())
        var images: [(String, CGImage)] = []
        for symbol in symbols {
            let source = try #require(PreviewExamples.source(for: symbol))
            let model = try await backend.render(source: source, directory: nil)
            #expect(!model.mesh.vertices.isEmpty, "\(symbol.name)")
            #expect(model.messages.isEmpty, "\(symbol.name): \(model.messages)")
            #expect(
                model.mesh.overlay.isEmpty != source.contains("%") || source.contains("#"),
                "\(symbol.name)"
            )
            images.append((symbol.name, try #require(SymbolPreviews.shared.draw(model, isDark: false))))
        }
        if let name = ProcessInfo.processInfo.environment["SCADIFIER_SNAPSHOTS"] {
            for (symbol, image) in images {
                let url = FileManager.default.temporaryDirectory
                    .appending(path: "\(name)-preview-\(symbol).png")
                let destination = try #require(
                    CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
                )
                CGImageDestinationAddImage(destination, image, nil)
                CGImageDestinationFinalize(destination)
            }
        }
    }
}
