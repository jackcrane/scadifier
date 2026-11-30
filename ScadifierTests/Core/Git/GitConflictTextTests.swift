import Testing

@testable import Scadifier

@Suite(.quick)
struct GitConflictTextTests {
    private let text = """
        a = 1;
        <<<<<<< HEAD
        width = 20;
        =======
        width = 30;
        >>>>>>> idea
        b = 2;
        <<<<<<< HEAD
        =======
        added();
        >>>>>>> idea

        """

    @Test func appliesEachChoice() {
        let conflict = GitConflictText(text)
        #expect(conflict.blocks.count == 2)
        #expect(
            conflict.resolved([0: .ours, 1: .ours]) == "a = 1;\nwidth = 20;\nb = 2;\n"
        )
        #expect(
            conflict.resolved([0: .theirs, 1: .theirs]) == "a = 1;\nwidth = 30;\nb = 2;\nadded();\n"
        )
        #expect(
            conflict.resolved([0: .both, 1: .custom("one();\ntwo();")])
                == "a = 1;\nwidth = 20;\nwidth = 30;\nb = 2;\none();\ntwo();\n"
        )
        // Written by hand as nothing, it leaves no blank line behind.
        #expect(conflict.resolved([0: .custom(""), 1: .ours]) == "a = 1;\nb = 2;\n")
    }

    @Test func saysWhereEachBlockIs() {
        let conflict = GitConflictText(text)
        #expect(conflict.context(before: 0) == ["a = 1;"])
        #expect(conflict.context(before: 1) == ["b = 2;"])
    }

    @Test func leavesOutTheCommonAncestorOfDiff3() {
        let conflict = GitConflictText(
            "<<<<<<< HEAD\nours\n||||||| base\nbefore\n=======\ntheirs\n>>>>>>> idea\n"
        )
        #expect(conflict.blocks == [.init(ours: ["ours"], theirs: ["theirs"])])
        #expect(conflict.resolved([0: .both]) == "ours\ntheirs\n")
    }

    @Test func keepsWindowsLineEndings() {
        let conflict = GitConflictText(
            "a\r\n<<<<<<< HEAD\r\nours\r\n=======\r\ntheirs\r\n>>>>>>> idea\r\nz\r\n"
        )
        #expect(conflict.resolved([0: .theirs]) == "a\r\ntheirs\r\nz\r\n")
    }

    @Test func leavesTextWithoutConflictsAlone() {
        for text in ["", "one", "one\n", "// =======\n=======\n>>>>>>> not open\n"] {
            let conflict = GitConflictText(text)
            #expect(conflict.blocks.isEmpty)
            #expect(conflict.resolved([:]) == text)
        }
    }

    /// Half-edited markers must not cost the user the rest of the file.
    @Test(arguments: [
        "a\n<<<<<<< HEAD\nours\n=======\ntheirs\n",
        "a\n<<<<<<< HEAD\nours\nmore\n",
        "a\n<<<<<<< HEAD\nours\n||||||| base\nbefore\n",
    ])
    func losesNothingOfAnUnfinishedBlock(text: String) {
        let conflict = GitConflictText(text)
        #expect(conflict.blocks.isEmpty)
        #expect(conflict.resolved([:]) == text)
    }
}
