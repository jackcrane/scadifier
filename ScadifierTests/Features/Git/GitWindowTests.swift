import Foundation
import Testing

@testable import Scadifier

/// The git tab beside the files, and what happens to tabs git changes under.
@Suite(.quick(.seconds(5)), .serialized)
struct GitWindowTests {
    @Test func opensOneGitTabAndKeepsItWhileFilesAreShown() {
        let workspace = Workspace()
        workspace.newDocument()
        #expect(workspace.gitTab == nil)
        workspace.gitView = .changes(path: "a.scad")
        workspace.gitView = .history(commit: nil)
        #expect(workspace.gitTab == .history(commit: nil))
        workspace.select(workspace.activeTab)
        #expect(workspace.gitView == nil)
        #expect(workspace.gitTab != nil)
        workspace.showGitTab()
        #expect(workspace.gitView == .history(commit: nil))
        workspace.closeGitTab()
        #expect(workspace.gitTab == nil)
        workspace.showGitTab()
        #expect(workspace.gitView == nil)
    }

    @Test func comparesCommitsAsModelsAndChangesAsCode() {
        let workspace = Workspace()
        workspace.gitView = .history(commit: "abc")
        #expect(workspace.gitComparesVisually)
        workspace.gitView = .changes(path: "a.scad")
        #expect(!workspace.gitComparesVisually)
        // A choice made by hand lasts until something else is opened.
        workspace.gitComparesVisually = true
        workspace.select(workspace.activeTab)
        workspace.showGitTab()
        #expect(workspace.gitComparesVisually)
        workspace.gitView = .changes(path: "a.scad")
        #expect(!workspace.gitComparesVisually)
    }

    @Test func stepsThroughTheGitTabAfterTheFiles() {
        let workspace = Workspace()
        workspace.newDocument()
        workspace.newDocument()
        let tabs = workspace.openTabs
        workspace.gitView = .changes(path: nil)
        workspace.selectNeighbor(1)
        #expect(workspace.gitView == nil)
        #expect(workspace.activeTab.id == tabs[0].id)
        workspace.selectNeighbor(-1)
        #expect(workspace.gitView != nil)
        workspace.selectNeighbor(-1)
        #expect(workspace.activeTab.id == tabs[1].id)
    }

    @Test func dropsUnsavedEditsWhenAsked() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).scad")
        try Data("saved\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let tab = try DocumentTab(contentsOf: url)
        tab.editor.reload("typed\n")
        tab.take(written: nil, buffer: nil)
        #expect(tab.isEdited)
        tab.revertEdits()
        #expect(!tab.isEdited)
        #expect(tab.editor.matches("saved\n"))
        tab.release()
    }
}
