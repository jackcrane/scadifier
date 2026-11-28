import AppKit
import Testing

@testable import Scadifier

/// Times the main thread on large files. Set SCADIFIER_PROFILE to run.
@MainActor
@Suite(
    .quick(.seconds(120)),
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["SCADIFIER_PROFILE"] != nil)
)
struct PerformanceTests {
    private func source(lines: Int) -> String {
        (0..<lines / 10).map { index in
            """
            // Part \(index)
            module part_\(index)(size = 10, label = "p\(index)") {
                difference() {
                    cube([size, size, size / 2], center = true);
                    translate([0, 0, 1])
                        cylinder(h = size, r = size / 4, $fn = 32);
                }
            }
            part_\(index)(size = \(index % 20 + 5));


            """
        }.joined()
    }

    private func milliseconds(_ work: () -> Void) -> Double {
        let start = ContinuousClock.now
        work()
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1_000
    }

    @Test(arguments: [1_000, 5_000, 20_000])
    func typingAndScrolling(_ count: Int) async throws {
        let text = source(lines: count)
        var harness: EditorHarness!
        let open = milliseconds {
            harness = EditorHarness(text)
            harness.window.displayIfNeeded()
        }
        try await harness.wait(1.5)
        let editor = harness.editor
        var report = "PROFILE lines=\(count) open=\(Int(open))ms"

        for (name, line) in [("top", 3), ("middle", count / 2 + 3), ("end", count - 5)] {
            editor.center(line: line)
            harness.place(editor.lines.start(ofLine: line))
            editor.textView.scrollRangeToVisible(editor.textView.selectedRange())
            try await harness.wait(0.5)
            var times: [Double] = []
            for character in "\ntranslate([1, 2, 3]) cube(size = 4);\n" {
                times.append(
                    milliseconds {
                        if character == "\n" {
                            editor.textView.insertNewline(nil)
                        } else {
                            editor.textView.insertText(
                                String(character),
                                replacementRange: NSRange(location: NSNotFound, length: 0)
                            )
                        }
                        harness.window.displayIfNeeded()
                    }
                )
                // Let background results land between keystrokes, and time applying them.
                try await Task.sleep(for: .milliseconds(30))
                times.append(milliseconds { harness.window.displayIfNeeded() })
            }
            times.sort()
            report += String(
                format: " | %@ key median=%.1f p95=%.1f max=%.1f",
                name,
                times[times.count / 2],
                times[times.count * 95 / 100],
                times.last!
            )
        }

        var scrolls: [Double] = []
        for step in 0..<60 {
            scrolls.append(
                milliseconds {
                    editor.center(line: step * (count - 100) / 60)
                    harness.window.displayIfNeeded()
                }
            )
        }
        scrolls.sort()
        report += String(format: " | scroll jump median=%.1f max=%.1f", scrolls[30], scrolls.last!)
        editor.center(line: 3)
        harness.place(0)
        let lag = milliseconds {
            editor.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            editor.waitForSyntax()
        }
        report += String(format: " | background decoration after a keystroke=%.0f", lag)
        try report.appending("\n").write(
            to: URL.temporaryDirectory.appendingPathComponent("profile-\(count).txt"),
            atomically: true,
            encoding: .utf8
        )
    }
}
