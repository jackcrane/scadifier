import Testing

@testable import Scadifier

@Suite(.quick)
struct GitPatchTests {
    @Test func numbersTheLinesOfEachSide() throws {
        let patch = GitPatch(
            """
            diff --git a/main.scad b/main.scad
            index 1111..2222 100644
            --- a/main.scad
            +++ b/main.scad
            @@ -3,3 +3,4 @@ module a() {
             one
            -two
            +2
            +2.5
             three

            """
        )
        let file = try #require(patch.files.first)
        #expect(file.path == "main.scad")
        let lines = try #require(file.hunks.first?.lines)
        #expect(lines.map(\.kind) == [.context, .removed, .added, .added, .context])
        #expect(lines.map(\.old) == [3, 4, nil, nil, 5])
        #expect(lines.map(\.new) == [3, nil, 4, 5, 6])
        #expect(file.added == 2)
        #expect(file.removed == 1)
    }

    /// A removed line starting `-- ` prints as `--- `, which is also a file header.
    @Test func doesNotTakeContentForHeaders() throws {
        let patch = GitPatch(
            """
            diff --git a/a.scad b/a.scad
            --- a/a.scad
            +++ b/a.scad
            @@ -1,2 +1,2 @@
            --- a/not a header
            -diff --git a/no b/no
            +++ b/also content
            +@@ -9 +9 @@

            """
        )
        #expect(patch.files.map(\.path) == ["a.scad"])
        #expect(
            patch.files[0].hunks[0].lines.map(\.text) == [
                "-- a/not a header", "diff --git a/no b/no", "++ b/also content", "@@ -9 +9 @@",
            ]
        )
    }

    @Test func readsNewDeletedRenamedAndBinaryFiles() {
        let patch = GitPatch(
            """
            diff --git a/new file.scad b/new file.scad
            new file mode 100644
            --- /dev/null
            +++ b/new file.scad\t
            @@ -0,0 +1 @@
            +cube();
            \\ No newline at end of file
            diff --git a/gone.scad b/gone.scad
            deleted file mode 100644
            --- a/gone.scad
            +++ /dev/null
            @@ -1 +0,0 @@
            -sphere();
            diff --git a/old.scad b/moved.scad
            similarity index 100%
            rename from old.scad
            rename to moved.scad
            diff --git a/part.stl b/part.stl
            Binary files a/part.stl and b/part.stl differ

            """
        )
        #expect(patch.files.map(\.path) == ["new file.scad", "gone.scad", "moved.scad", "part.stl"])
        #expect(patch.files[0].isNew)
        #expect(patch.files[0].hunks[0].lines.count == 1)
        #expect(patch.files[1].isDeleted)
        #expect(patch.files[2].original == "old.scad")
        #expect(patch.files[3].isBinary)
    }

    @Test func readsWindowsLineEndings() {
        let patch = GitPatch(
            "diff --git a/a b/a\n--- a/a\n+++ b/a\n@@ -1 +1 @@\n-one\r\n+two\r\n"
        )
        #expect(patch.files.first?.hunks.first?.lines.map(\.text) == ["one", "two"])
    }
}
