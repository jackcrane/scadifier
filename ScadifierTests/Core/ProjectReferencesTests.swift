import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct ProjectReferencesTests {
    @Test func findsStatementsAndNotWhatIsCommentedOut() {
        let text = """
            // include <a.scad>
            /* use <b.scad> */
            include <lib/c.scad>
            use<../d.scad>
            echo("include <e.scad>");
            """
        #expect(SourceReferences.references(in: text).map(\.path) == ["lib/c.scad", "../d.scad"])
    }

    @Test func listsWhatReadsAFileBeingRemoved() {
        let sources = [
            (path: "/p/main.scad", text: "include <lib/a.scad>"),
            (path: "/p/other.scad", text: "cube();"),
            (path: "/p/lib/b.scad", text: "use <a.scad>"),
        ]
        #expect(
            ProjectReferences.dependents(on: "/p/lib/a.scad", in: sources) == [
                "/p/main.scad", "/p/lib/b.scad",
            ]
        )
        // What goes with the folder does not count.
        #expect(ProjectReferences.dependents(on: "/p/lib", in: sources) == ["/p/main.scad"])
    }

    @Test func rewritesReferencesToAMovedFile() {
        let move = ProjectReferences.Move(from: "/p/lib/a.scad", to: "/p/lib/z.scad")
        let text = "include <lib/a.scad>\nuse <MCAD/gears.scad>\n"
        let updated = ProjectReferences.updating(text, at: "/p/main.scad", for: move) {
            $0.hasPrefix("/p/lib/a")
        }
        #expect(updated == "include <lib/z.scad>\nuse <MCAD/gears.scad>\n")
    }

    @Test func keepsAMovedFilesOwnReferencesGood() {
        let move = ProjectReferences.Move(from: "/p/a.scad", to: "/p/deep/a.scad")
        let updated = ProjectReferences.updating("use <b.scad>", at: "/p/a.scad", for: move) { _ in true }
        #expect(updated == "use <../b.scad>")
    }
}
