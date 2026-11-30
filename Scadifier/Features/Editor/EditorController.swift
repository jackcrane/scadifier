import AppKit

/// Owns one editor: its views, the text version, and the background work that
/// decorates the text. Edits apply immediately; results arrive later and are
/// dropped if the text has moved on.
final class EditorController: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
    private(set) var theme: EditorTheme
    /// Columns per level of indentation. Text already written is left as it is.
    var tabSize = TabSize.standard {
        didSet {
            guard tabSize != oldValue else { return }
            syntax.setTabSize(tabSize)
            apply(theme: theme)
        }
    }
    /// Point size of the code, and of what is drawn around it.
    var textSize = TextSize.standard {
        didSet {
            guard textSize != oldValue else { return }
            dismissPopups()
            let visible = visibleLineRange()
            var resized = theme
            resized.fontSize = CGFloat(textSize)
            apply(theme: resized)
            view.needsLayout = true  // the line numbers change width
            // The same part of the file stays in view.
            if textView.window != nil { center(line: (visible.lowerBound + visible.upperBound) / 2) }
        }
    }
    let status = EditorStatus()
    let outline = OutlineModel()

    let textView: CodeTextView
    let scrollView = NSScrollView()
    let gutter = GutterView()
    let minimap = MinimapView()
    private(set) var view: EditorContainerView!

    let folding = FoldingController()
    private let layoutManager = NSLayoutManager()
    private let textStorage = NSTextStorage()
    /// Its own, not the window's: ⌘Z must not reach into a file in another tab.
    private let undoHistory = UndoManager()

    private(set) var version = 0
    private(set) var lines = LineIndex()
    private var snapshot: SyntaxSnapshot?
    private var syntax: SyntaxService!

    private(set) var syntaxDiagnostics: [Diagnostic] = []
    private(set) var compilerDiagnostics: [Diagnostic] = []
    private(set) var bracketOffsets: [Int] = []
    /// What each `echo` printed, shown after its line.
    private(set) var echoBoxes: [EchoBox] = []
    var autoClosers: Set<Int> = []

    private let completionEngine: CompletionEngine
    let completionPanel = CompletionPanel()
    /// Documentation for what the pointer rests on.
    let hoverPanel = CompletionPanel()
    var hoverDocumentationDelay: Duration = .seconds(1)
    private var hoveredTarget: HoverTarget?
    private var documentationTask: Task<Void, Never>?
    private var completionRange = NSRange(location: 0, length: 0)
    private var completionTask: Task<Void, Never>?
    /// Where the name of the call whose help was dismissed starts.
    private var dismissedCall: Int?
    /// Where the pointer went down, while the button is still held.
    var pressedCaret: Int?

    let diagnosticPopover = DiagnosticPopover()
    private var hoverTask: Task<Void, Never>?

    var compiler: (any CompilerBackend)? {
        didSet { compilerChanged() }
    }
    /// Where relative `include` and `use` paths start; `nil` for nowhere.
    var directory: URL? {
        didSet { if directory != oldValue { recheck() } }
    }
    /// The project folder the file is being worked on in.
    var rootDirectory: URL?
    var compilerDebounce: Duration = .milliseconds(600)
    /// Called after each change to the text.
    var onTextChange: (() -> Void)?
    /// Called when a highlight mark is set or cleared in the gutter.
    var onHighlightChange: (() -> Void)?
    /// Called with the path of an `include` or `use` that was ⌘- or ⌥-clicked.
    var onOpenReference: ((String) -> Void)?
    /// Where the statements marked for highlighting begin.
    private(set) var highlightMarks: Set<Int> = []
    private var compileTask: Task<Void, Never>?

    private var needsInvalidation: [NSRange] = []
    private var paragraphStyles: [Int: NSParagraphStyle] = [:]
    /// Edited text whose paragraphs still need their indent. Restyling during the
    /// edit itself would move the caret.
    private var needsIndent: NSRange?
    private var characterRange: NSRange?

    init(
        text: String = "",
        theme: EditorTheme = .scadifier,
        compiler: (any CompilerBackend)? = nil,
        completionEngine: CompletionEngine = CompletionEngine()
    ) {
        self.theme = theme
        self.completionEngine = completionEngine

        textStorage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 800, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 4
        layoutManager.addTextContainer(container)
        textView = CodeTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: container)
        super.init()

        layoutManager.delegate = folding
        layoutManager.allowsNonContiguousLayout = true
        textStorage.delegate = self
        configureViews()

        syntax = SyntaxService { [weak self] result in self?.receive(result) }
        completionPanel.onAccept = { [weak self] in self?.acceptCompletion() }
        outline.onJump = { [weak self] item in self?.jump(to: item) }
        outline.onInsertExample = { [weak self] in self?.insertExample() }
        apply(theme: theme)
        setText(text)
        self.compiler = compiler
        compilerChanged()  // `didSet` does not run during initialization
    }

    private func configureViews() {
        textView.editor = self
        textView.delegate = self
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = NSSize(width: 0, height: 3)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.setAccessibilityLabel("Code editor")

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true  // hidden while the minimap stands in for it
        scrollView.drawsBackground = true
        scrollView.findBarPosition = .aboveContent

        gutter.editor = self
        minimap.editor = self
        view = EditorContainerView(gutter: gutter, scrollView: scrollView, minimap: minimap)

        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(viewportChanged),
                name: name,
                object: scrollView.contentView
            )
        }
    }

    // MARK: Theme and text

    func apply(theme: EditorTheme) {
        self.theme = theme
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = theme.lineHeight
        paragraph.maximumLineHeight = theme.lineHeight
        paragraph.tabStops = []
        paragraph.defaultTabInterval =
            (" " as NSString).size(withAttributes: [.font: theme.font]).width * CGFloat(tabSize)
        let natural = theme.font.ascender - theme.font.descender + theme.font.leading
        let attributes: [NSAttributedString.Key: Any] = [
            .font: theme.font,
            .foregroundColor: theme.text.nsColor,
            .paragraphStyle: paragraph,
            .baselineOffset: (theme.lineHeight - natural) / 2,
        ]
        textView.typingAttributes = attributes
        textView.defaultParagraphStyle = paragraph
        paragraphStyles = [:]
        textStorage.setAttributes(attributes, range: NSRange(location: 0, length: textStorage.length))
        indentWrappedLines(in: NSRange(location: 0, length: textStorage.length))
        textView.backgroundColor = theme.background.nsColor
        textView.insertionPointColor = theme.caret.nsColor
        textView.selectedTextAttributes = [.backgroundColor: theme.selection.nsColor]
        scrollView.backgroundColor = theme.background.nsColor
        syntax?.setViewport(NSRange(location: 0, length: 0))
        updateViewport()
        redraw()
    }

    var text: String { textStorage.string }

    /// Whether the text is exactly `string`, without copying it out to see.
    func matches(_ string: String) -> Bool {
        textStorage.mutableString.isEqual(to: string)
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        undoHistory
    }

    // MARK: Highlight marks

    /// Marks or unmarks a line, as a breakpoint would. `false` if there is nothing
    /// on the line to highlight.
    @discardableResult
    func toggleHighlight(onLine line: Int) -> Bool {
        let marked = highlightMarks.filter { lines.line(at: $0) == line }
        if !marked.isEmpty {
            highlightMarks.subtract(marked)
        } else if let start = highlightableStart(onLine: line) {
            highlightMarks.insert(start)
        } else {
            return false
        }
        gutter.needsDisplay = true
        onHighlightChange?()
        return true
    }

    /// Where the statement that marking `line` would highlight begins.
    func highlightableStart(onLine line: Int) -> Int? {
        HighlightMarks.statementStart(
            in: currentTree ?? SyntaxTree.parse(text),
            line: lines.contentRange(ofLine: line)
        )
    }

    var highlightedLines: Set<Int> {
        Set(highlightMarks.map { lines.line(at: $0) })
    }

    /// `source`, which is the editor's text, with a `#` on each marked statement.
    func addingHighlights(to source: String) -> String {
        guard !highlightMarks.isEmpty else { return source }
        return HighlightMarks.apply(
            highlightMarks,
            to: source,
            tree: currentTree ?? SyntaxTree.parse(source)
        )
    }

    /// A mark stays with the first character of its statement, and goes when that
    /// is deleted.
    private func shiftHighlightMarks(by edit: TextEdit) {
        highlightMarks = Set(
            highlightMarks.compactMap { mark in
                if mark == edit.range.location, edit.newLength > 0, edit.range.length > 0 { return mark }
                return edit.shift(NSRange(location: mark, length: 1))?.location
            }
        )
    }

    func setText(_ string: String) {
        folding.collapsed.forEach(folding.expand)
        highlightMarks = []
        echoBoxes = []
        textStorage.beginEditing()
        textStorage.replaceCharacters(
            in: NSRange(location: 0, length: textStorage.length),
            with: NSAttributedString(string: string, attributes: textView.typingAttributes)
        )
        textStorage.endEditing()
        needsIndent = nil
        indentWrappedLines(in: NSRange(location: 0, length: textStorage.length))
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        autoClosers = []
        // A whole new document: reparse from scratch.
        syntax.reset(textStorage.string, version: version)
        updateStatusPosition()
    }

    // MARK: Edits

    /// Wrapped lines continue one level in from where their line starts.
    private func indentWrappedLines(in range: NSRange) {
        let string = textStorage.mutableString
        guard string.length > 0, let base = textView.defaultParagraphStyle else { return }
        let width = (" " as NSString).size(withAttributes: [.font: theme.font]).width
        var location = string.lineRange(for: range).location
        let end = NSMaxRange(string.lineRange(for: range))
        // Batched: outside an editing group, each line would be processed on its own.
        textStorage.beginEditing()
        defer { textStorage.endEditing() }
        while location < end {
            let line = string.lineRange(for: NSRange(location: location, length: 0))
            var columns = 0
            var index = line.location
            while index < NSMaxRange(line), columns < 40 {
                let unit = string.character(at: index)
                if unit == 0x20 {
                    columns += 1
                } else if unit == 0x09 {
                    columns += tabSize
                } else {
                    break
                }
                index += 1
            }
            let indent = CGFloat(columns + tabSize) * width
            let existing = textStorage.attribute(.paragraphStyle, at: line.location, effectiveRange: nil)
            if (existing as? NSParagraphStyle)?.headIndent != indent {
                let style =
                    paragraphStyles[columns]
                    ?? {
                        let style = base.mutableCopy() as! NSMutableParagraphStyle
                        style.headIndent = indent
                        paragraphStyles[columns] = style
                        return style
                    }()
                textStorage.addAttribute(.paragraphStyle, value: style, range: line)
            }
            location = NSMaxRange(line)
        }
    }

    func textStorage(
        _ textStorage: NSTextStorage,
        willProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        // Fixing up attributes widens the range reported later, so note the real one now.
        if editedMask.contains(.editedCharacters) { characterRange = editedRange }
    }

    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range reportedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        let editedRange = characterRange ?? reportedRange
        characterRange = nil
        let edit = TextEdit(
            range: NSRange(location: editedRange.location, length: editedRange.length - delta),
            newLength: editedRange.length
        )
        var replacement = [UInt16](repeating: 0, count: editedRange.length)
        replacement.withUnsafeMutableBufferPointer {
            if let base = $0.baseAddress { textStorage.mutableString.getCharacters(base, range: editedRange) }
        }

        version += 1
        let oldLineCount = lines.lineCount
        lines.replace(edit.range, with: replacement)
        syntax?.apply(edit, replacement: replacement, version: version)

        needsInvalidation += folding.apply(edit)
        needsIndent = needsIndent.map { NSUnionRange(edit.shift($0) ?? $0, editedRange) } ?? editedRange
        let lineDelta = lines.lineCount - oldLineCount
        shiftFoldControls(from: lines.line(at: edit.range.location), by: lineDelta)
        syntaxDiagnostics = shift(syntaxDiagnostics, by: edit)
        compilerDiagnostics = shift(compilerDiagnostics, by: edit)
        publishProblems()  // their lines may have moved
        bracketOffsets = []
        shiftHighlightMarks(by: edit)
        // A call edited inside no longer says what its box does.
        echoBoxes = echoBoxes.compactMap { box in
            guard let range = edit.shift(box.range) else { return nil }
            var moved = box
            moved.range = range
            return moved
        }
        autoClosers = Set(
            autoClosers.compactMap { offset in
                if offset >= NSMaxRange(edit.range) { return offset + edit.delta }
                return offset >= edit.range.location ? nil : offset
            }
        )

        minimap.invalidateRows()
        gutter.needsDisplay = true
        if gutter.frame.width != gutter.preferredWidth { view.needsLayout = true }
        scheduleCheck(after: compilerDebounce)
        onTextChange?()
        hideHoverDocumentation()
    }

    private func shift(_ diagnostics: [Diagnostic], by edit: TextEdit) -> [Diagnostic] {
        diagnostics.compactMap { diagnostic in
            guard let range = edit.shift(diagnostic.range) else { return nil }
            var moved = diagnostic
            moved.range = range
            return moved
        }
    }

    /// Keeps gutter fold controls beside their lines until the next parse.
    private func shiftFoldControls(from line: Int, by delta: Int) {
        guard delta != 0 else { return }
        folding.setAvailable(
            folding.available.values.compactMap { fold in
                if fold.line < line { return fold }
                if fold.line + delta <= line { return nil }
                var moved = fold
                moved.line += delta
                moved.hidden.location = max(0, moved.hidden.location)
                return moved
            }
        )
    }

    func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affected: NSRange,
        replacementString: String?
    ) -> Bool {
        guard replacementString != nil else { return true }
        // An edit that would change hidden text opens the fold instead.
        let clipped = folding.collapsed.filter {
            NSIntersectionRange($0, affected).length > 0
                && !(affected.location <= $0.location && NSMaxRange(affected) >= NSMaxRange($0))
        }
        guard !clipped.isEmpty, textView.undoManager?.isUndoing != true,
            textView.undoManager?.isRedoing != true
        else { return true }
        clipped.forEach(expand)
        return false
    }

    func textDidChange(_ notification: Notification) {
        if let range = needsIndent {
            needsIndent = nil
            let clipped = NSIntersectionRange(range, NSRange(location: 0, length: textStorage.length))
            indentWrappedLines(
                in: clipped.length > 0 ? clipped : NSRange(location: textStorage.length, length: 0)
            )
        }
        needsInvalidation.forEach(invalidateLayout)
        needsInvalidation = []
        redraw()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        let selection = textView.selectedRange()
        updateStatusPosition()
        updateBrackets()
        outline.update(caret: selection.location)
        if completionPanel.isVisible {
            let leftPrefix =
                !completionPanel.model.isHelpOnly
                && (selection.location < completionRange.location
                    || selection.location > NSMaxRange(completionRange) + 1)
            if leftPrefix || completionPanel.model.isHelpOnly { requestCompletions(explicitly: false) }
        }
        updateMinimapVisibility()
        diagnosticPopover.close()
        gutter.needsDisplay = true
    }

    func textView(
        _ textView: NSTextView,
        willChangeSelectionFromCharacterRange old: NSRange,
        toCharacterRange new: NSRange
    ) -> NSRange {
        if folding.collapsed.isEmpty { return new }
        if new.length > 0 {
            // Selecting into a fold (find, shift-click) opens it.
            for range in folding.collapsed {
                let startsInside = new.location > range.location && new.location < NSMaxRange(range)
                let endsInside = NSMaxRange(new) > range.location && NSMaxRange(new) < NSMaxRange(range)
                if startsInside || endsInside { expand(range) }
            }
            return new
        }
        // The caret steps over a fold as if it were one character.
        for range in folding.collapsed where new.location > range.location && new.location < NSMaxRange(range)
        {
            let forward = new.location > old.location
            return NSRange(location: forward ? NSMaxRange(range) : range.location, length: 0)
        }
        return new
    }

    private func updateStatusPosition() {
        let location = textView.selectedRange().location
        let line = lines.line(at: location)
        status.line = line + 1
        status.column = location - lines.start(ofLine: line) + 1
    }

    // MARK: Syntax results

    private var currentTree: SyntaxTree? {
        snapshot?.version == version ? snapshot?.tree : nil
    }

    var indenter: Indenter {
        Indenter(
            text: textStorage.mutableString,
            tree: currentTree,
            unit: TabSize.unit(tabSize)
        )
    }

    func isInCommentOrString(_ offset: Int) -> Bool {
        currentTree.map { SyntaxAnalysis.isInCommentOrString(at: offset, in: $0) } ?? false
    }

    private func receive(_ result: SyntaxResult) {
        switch result {
        case .snapshot(let new):
            guard new.version == version else { return }
            snapshot = new
            updateBrackets()
        case .highlights(let resultVersion, let range, let spans):
            guard resultVersion == version else { return }
            applyHighlights(spans, in: range)
        case .structure(let resultVersion, let folds, let issues, let items, let isBlank):
            guard resultVersion == version else { return }
            outline.update(items: items, isDocumentBlank: isBlank)
            outline.update(caret: textView.selectedRange().location)
            folding.setAvailable(folds)
            syntaxDiagnostics = issues.map {
                Diagnostic(range: $0.range, severity: .error, message: $0.message, origin: .syntax)
            }
            diagnosticsChanged()
        case .overview(let resultVersion, let content):
            guard resultVersion == version else { return }
            minimap.setContent(content)
        }
    }

    private func applyHighlights(_ spans: [HighlightSpan], in range: NSRange) {
        let length = textStorage.length
        let whole = NSRange(location: 0, length: length)
        let target = NSIntersectionRange(range, whole)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: target)
        var colors: [TokenKind: NSColor] = [:]
        for span in spans {
            let clipped = NSIntersectionRange(span.range, target)
            guard clipped.length > 0 else { continue }
            let color = colors[span.kind] ?? theme.color(for: span.kind).nsColor
            colors[span.kind] = color
            layoutManager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: clipped)
        }
        applyWeights(spans, in: target)
    }

    /// Sets heavier faces on emphasized tokens, touching only what changed.
    private func applyWeights(_ spans: [HighlightSpan], in target: NSRange) {
        guard target.length > 0 else { return }
        var heavy = IndexSet()
        for span in spans {
            let clipped = NSIntersectionRange(span.range, target)
            guard clipped.length > 0 else { continue }
            let indexes = clipped.location..<NSMaxRange(clipped)
            if theme.emphasized.contains(span.kind) {
                heavy.insert(integersIn: indexes)
            } else {
                heavy.remove(integersIn: indexes)
            }
        }
        let regularFont = theme.font
        let heavyFont = theme.emphasizedFont
        var changes: [(NSRange, NSFont)] = []
        textStorage.enumerateAttribute(.font, in: target) { value, range, _ in
            let current = value as? NSFont
            let whole = IndexSet(integersIn: range.location..<NSMaxRange(range))
            for (indexes, font) in [
                (whole.intersection(heavy), heavyFont), (whole.subtracting(heavy), regularFont),
            ]
            where current != font {
                for run in indexes.rangeView {
                    changes.append((NSRange(location: run.lowerBound, length: run.count), font))
                }
            }
        }
        guard !changes.isEmpty else { return }
        textStorage.beginEditing()
        for (range, font) in changes {
            textStorage.addAttribute(.font, value: font, range: range)
        }
        textStorage.endEditing()
    }

    private func updateBrackets() {
        let selection = textView.selectedRange()
        var found: [Int] = []
        if selection.length == 0, let tree = currentTree,
            let pair = SyntaxAnalysis.bracketPair(
                at: selection.location,
                in: tree,
                length: textStorage.length
            )
        {
            found = [pair.0, pair.1]
        }
        if found != bracketOffsets {
            bracketOffsets = found
            textView.needsDisplay = true
        }
    }

    // MARK: Compiler

    private func compilerChanged() {
        status.compiler = compiler == nil ? .unavailable : .waiting
        if compiler == nil {
            status.logs = []
            echoBoxes = []
            setCompilerDiagnostics([])
        }
        scheduleCheck(after: .milliseconds(50))
    }

    /// Checks again, as when a file this one reads has been written.
    func recheck() {
        scheduleCheck(after: .milliseconds(50))
    }

    private func scheduleCheck(after delay: Duration) {
        compileTask?.cancel()
        guard let compiler else { return }
        if status.compiler != .waiting { status.compiler = .waiting }
        let requested = version
        let directory = directory
        compileTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
                guard let self, requested == self.version else { return }
                self.status.compiler = .checking
                let source = self.textStorage.mutableString.copy() as! String
                let report = try await compiler.check(source: source, directory: directory)
                // Results for text that has since changed are discarded.
                guard requested == self.version, !Task.isCancelled else { return }
                self.status.compiler = .finished
                if self.status.logs != report.echoes { self.status.logs = report.echoes }
                self.echoBoxes = EchoBox.boxes(for: report.echoes, in: source)
                let reports = report.diagnostics
                self.status.unplaced = reports.filter { $0.line == nil || $0.otherFile != nil }
                self.setCompilerDiagnostics(
                    DiagnosticPlacement.place(reports, in: self.textStorage.mutableString, lines: self.lines)
                )
            } catch is CancellationError {
            } catch {
                guard let self, requested == self.version else { return }
                self.status.compiler = .failed(error.localizedDescription)
                self.status.unplaced = []
                self.status.logs = []
                self.echoBoxes = []
                self.setCompilerDiagnostics([])
            }
        }
    }

    private func setCompilerDiagnostics(_ diagnostics: [Diagnostic]) {
        compilerDiagnostics = diagnostics
        if compiler == nil { status.unplaced = [] }
        diagnosticsChanged()
    }

    var allDiagnostics: [Diagnostic] {
        syntaxDiagnostics + compilerDiagnostics
    }

    private func diagnosticsChanged() {
        publishProblems()
        redraw()
    }

    /// Brings the status bar and the Errors panel up to date.
    private func publishProblems() {
        let all = allDiagnostics
        let errors = all.count { $0.severity == .error }
        let warnings = all.count { $0.severity == .warning }
        let problems = Problem.list(all, unplaced: status.unplaced, lines: lines)
        if status.errorCount != errors { status.errorCount = errors }
        if status.warningCount != warnings { status.warningCount = warnings }
        if status.problems != problems { status.problems = problems }
    }

    /// The line a diagnostic is shown on: its own, or the fold header hiding it.
    private func visibleLine(of diagnostic: Diagnostic) -> Int {
        let location = diagnostic.range.location
        if let hidden = folding.hiddenRange(containing: location) {
            return lines.line(at: hidden.location)
        }
        return lines.line(at: location)
    }

    func diagnostics(onVisibleLine line: Int) -> [Diagnostic] {
        allDiagnostics.filter { visibleLine(of: $0) == line }
    }

    func worstSeverityByVisibleLine() -> [Int: DiagnosticSeverity] {
        var result: [Int: DiagnosticSeverity] = [:]
        for diagnostic in allDiagnostics {
            let line = visibleLine(of: diagnostic)
            result[line] = max(result[line] ?? .warning, diagnostic.severity)
        }
        return result
    }

    /// Moves to the next diagnostic of a severity after the caret, wrapping around.
    func selectNextDiagnostic(_ severity: DiagnosticSeverity) {
        let matching = allDiagnostics.filter { $0.severity == severity }
            .sorted { $0.range.location < $1.range.location }
        let caret = textView.selectedRange().location
        guard let target = matching.first(where: { $0.range.location > caret }) ?? matching.first else {
            return
        }
        select(target)
    }

    /// The number of the `echo` call the character at `offset` is part of.
    func echoCall(at offset: Int) -> Int? {
        let before = textStorage.mutableString.substring(to: min(offset, textStorage.length))
        return EchoInstrumentation.call(at: before.unicodeScalars.count, in: text)
    }

    /// Asks the Logs panel for what the `echo` drawn under `point` printed. False
    /// if there is no `echo` there.
    func revealLog(at point: NSPoint) -> Bool {
        guard let offset = characterOffset(at: point), let number = echoCall(at: offset) else { return false }
        status.logReveal = LogReveal(number: number)
        return true
    }

    /// Where each box is drawn: after the text of the line its call ends on.
    private func echoBoxRects() -> [(box: EchoBox, rect: NSRect)] {
        guard !echoBoxes.isEmpty, let container = textView.textContainer else { return [] }
        let visible = visibleCharacterRange()
        let origin = textView.textContainerOrigin
        let string = textStorage.mutableString
        // The minimap floats over the end of long lines.
        let limit =
            minimap.isHidden || textView.window == nil
            ? textView.bounds.maxX : textView.convert(minimap.bounds, from: minimap).minX
        var result: [(box: EchoBox, rect: NSRect)] = []
        /// Where the next box on each row may start.
        var taken: [CGFloat: CGFloat] = [:]
        for box in echoBoxes where box.range.length > 0 && NSMaxRange(box.range) <= string.length {
            let last = NSMaxRange(box.range) - 1
            var end = 0
            string.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: last, length: 0))
            let tail = max(last, end - 1)
            guard NSLocationInRange(tail, visible), folding.hiddenRange(containing: last) == nil,
                folding.hiddenRange(containing: tail) == nil
            else { continue }
            let glyph = layoutManager.glyphIndexForCharacter(at: tail)
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let x = taken[line.minY] ?? used.maxX - container.lineFragmentPadding + origin.x + 10
            let wanted = ceil((box.text as NSString).size(withAttributes: echoBoxAttributes).width) + 12
            let width = min(wanted, 320, limit - x - 4)
            // Rather no box than one over the code.
            guard width >= min(wanted, 28) else { continue }
            let rect = NSRect(x: x, y: line.minY + origin.y + 1, width: width, height: line.height - 2)
            taken[line.minY] = rect.maxX + 6
            result.append((box, rect))
        }
        return result
    }

    private var echoBoxAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = .center
        return [
            .font: NSFont.monospacedSystemFont(ofSize: theme.fontSize - 1, weight: .regular),
            .foregroundColor: theme.foldPlaceholderText.nsColor,
            .paragraphStyle: paragraph,
        ]
    }

    func drawEchoBoxes(in dirtyRect: NSRect) {
        let attributes = echoBoxAttributes
        for (box, rect) in echoBoxRects() where rect.intersects(dirtyRect) {
            theme.foldPlaceholderBackground.nsColor.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            let label = box.text as NSString
            let height = label.size(withAttributes: attributes).height
            label.draw(
                in: NSRect(
                    x: rect.minX + 6,
                    y: rect.midY - height / 2,
                    width: rect.width - 12,
                    height: height
                ),
                withAttributes: attributes
            )
        }
    }

    func isEchoBox(at point: NSPoint) -> Bool {
        echoBoxRects().contains { $0.rect.contains(point) }
    }

    /// As ⌘-clicking the `echo` does, for a click on its box. False if there is no
    /// box under `point`.
    func revealLog(forBoxAt point: NSPoint) -> Bool {
        guard let hit = echoBoxRects().first(where: { $0.rect.contains(point) }) else { return false }
        status.logReveal = LogReveal(number: hit.box.number)
        return true
    }

    /// The path of the `include` or `use` statement the character at `offset` is in.
    func reference(at offset: Int) -> String? {
        SourceReferences.references(in: text).first { NSLocationInRange(offset, $0.statement) }?.path
    }

    func isReference(at point: NSPoint) -> Bool {
        onOpenReference != nil && characterOffset(at: point).flatMap(reference) != nil
    }

    /// Opens the file named by the statement drawn under `point`. `false` if there
    /// is no such statement there.
    func openReference(at point: NSPoint) -> Bool {
        guard let onOpenReference, let offset = characterOffset(at: point), let path = reference(at: offset)
        else { return false }
        dismissPopups()
        onOpenReference(path)
        return true
    }

    /// Selects a one-based line and brings it into view, if the file still has it.
    func jump(toLine line: Int) {
        guard line >= 1, line <= lines.lineCount else { return }
        let offset = lines.start(ofLine: line - 1)
        reveal(offset)
        textView.window?.makeFirstResponder(textView)
        let content = lines.contentRange(ofLine: line - 1)
        textView.setSelectedRange(content)
        center(line: line - 1)
        textView.showFindIndicator(for: content)
        dismissPopups()
    }

    /// Puts the caret on a listed problem, if it is on a line of this file.
    func select(_ problem: Problem) {
        guard let range = problem.range, NSMaxRange(range) <= textStorage.length else { return }
        select(
            Diagnostic(
                range: range,
                severity: problem.severity,
                message: problem.message,
                origin: problem.origin
            )
        )
    }

    private func select(_ target: Diagnostic) {
        reveal(target.range.location)
        textView.setSelectedRange(NSRange(location: target.range.location, length: 0))
        textView.scrollRangeToVisible(target.range)
        textView.window?.makeFirstResponder(textView)
        if let rect = rect(forCharacterAt: target.range.location) {
            diagnosticPopover.show([target], theme: theme, relativeTo: rect, of: textView)
        }
    }

    func showDiagnostics(onLine line: Int, relativeTo rect: NSRect, of view: NSView) {
        diagnosticPopover.show(diagnostics(onVisibleLine: line), theme: theme, relativeTo: rect, of: view)
    }

    func hover(at point: NSPoint?) {
        hoverTask?.cancel()
        var found: [Diagnostic] = []
        var anchor = NSRect.zero
        if let point {
            for diagnostic in allDiagnostics {
                for rect in rects(for: diagnostic.range) where rect.contains(point) {
                    found.append(diagnostic)
                    anchor = rect
                    break
                }
            }
        }
        // A problem under the pointer matters more than what the word means.
        hoverDocumentation(at: found.isEmpty ? point : nil)
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(found.isEmpty ? 200 : 350))
            guard !Task.isCancelled, let self else { return }
            if found.isEmpty {
                self.diagnosticPopover.close()
            } else {
                self.diagnosticPopover.show(found, theme: self.theme, relativeTo: anchor, of: self.textView)
            }
        }
    }

    /// The documented thing drawn under `point`, in the text view's coordinates.
    private func target(at point: NSPoint) -> HoverTarget? {
        guard let tree = currentTree, let offset = characterOffset(at: point) else { return nil }
        return HoverTarget.at(offset, in: textStorage.mutableString, tree: tree)
    }

    /// The character drawn under `point`, if any.
    private func characterOffset(at point: NSPoint) -> Int? {
        guard textStorage.length > 0, let container = textView.textContainer else { return nil }
        let origin = textView.textContainerOrigin
        let inContainer = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = layoutManager.glyphIndex(for: inContainer, in: container)
        let offset = layoutManager.characterIndexForGlyph(at: glyph)
        // The nearest glyph may be far away, past the end of a line.
        guard rect(forCharacterAt: offset)?.contains(point) == true else { return nil }
        return offset
    }

    private func hoverDocumentation(at point: NSPoint?) {
        let target = point.flatMap { self.target(at: $0) }
        // Moving about within one word does not restart the wait.
        guard target != hoveredTarget else { return }
        hoveredTarget = target
        documentationTask?.cancel()
        let engine = completionEngine
        documentationTask = Task { [weak self] in
            if self?.hoverPanel.isVisible == true {
                // Leave it up while the pointer travels to it or reads it.
                repeat {
                    try? await Task.sleep(for: .milliseconds(250))
                } while !Task.isCancelled && self?.isPointerOnHoverPanel == true
                if Task.isCancelled { return }
                self?.hoverPanel.hide()
            }
            guard let target, let delay = self?.hoverDocumentationDelay else { return }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }

            let symbol: Symbol?
            switch target.subject {
            case .modifier(let name): symbol = BuiltinOperators.modifiers[name]
            case .operation(let name): symbol = BuiltinOperators.operators[name]
            case .name(let name, let isCall):
                symbol = await engine.symbol(
                    named: name,
                    callable: isCall || BuiltinSymbols.keywords.contains(name),
                    context: CompletionContext(prefix: name, text: "", caret: 0)
                )
            }
            guard !Task.isCancelled, let self, let symbol, !self.completionPanel.isVisible,
                let window = self.textView.window
            else { return }
            let anchor = self.textView.firstRect(forCharacterRange: target.range, actualRange: nil)
            self.diagnosticPopover.close()
            self.hoverPanel.showHelp(symbol, anchor: anchor, parent: window, theme: self.theme)
        }
    }

    /// Whether the pointer is on the documentation, or just short of it.
    private var isPointerOnHoverPanel: Bool {
        hoverPanel.frame?.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation) == true
    }

    func hideHoverDocumentation() {
        documentationTask?.cancel()
        hoveredTarget = nil
        hoverPanel.hide()
    }

    func dismissPopups() {
        hideHoverDocumentation()
        hoverTask?.cancel()
        diagnosticPopover.close()
        hideCompletions()
    }

    // MARK: Outline

    /// Puts the caret on an outline entry's name, scrolled into view, and flashes it.
    func jump(to item: OutlineItem) {
        let location = min(item.nameRange.location, textStorage.length)
        let name = NSRange(
            location: location,
            length: min(item.nameRange.length, textStorage.length - location)
        )
        reveal(location)
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: location, length: 0))
        let line = lines.line(at: location)
        // Leave the view still if the line is already comfortably on screen.
        let visible = visibleLineRange()
        if line <= visible.lowerBound || line >= visible.upperBound - 1 { center(line: line) }
        textView.showFindIndicator(for: name)
        dismissPopups()
    }

    /// A starting point offered by the outline when the file is blank.
    private func insertExample() {
        let all = NSRange(location: 0, length: textStorage.length)
        textView.window?.makeFirstResponder(textView)
        // Through the text view's own checks, so it can be undone.
        guard textView.shouldChangeText(in: all, replacementString: Self.example) else { return }
        textStorage.replaceCharacters(
            in: all,
            with: NSAttributedString(string: Self.example, attributes: textView.typingAttributes)
        )
        textView.didChangeText()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
    }

    static let example = """
        size = 20;

        module rounded_cube(side, radius = 2) {
          minkowski() {
            cube(side - 2 * radius, center = true);
            sphere(radius);
          }
        }

        rounded_cube(size);

        """

    // MARK: Completion

    func userTyped(_ typed: String) {
        requestCompletions(explicitly: false)
    }

    func userDeleted() {
        if completionPanel.isVisible { requestCompletions(explicitly: false) }
    }

    /// Shows the completion list for the fragment before the caret or, failing that,
    /// help for the call whose parentheses hold the caret.
    func requestCompletions(explicitly: Bool) {
        completionTask?.cancel()
        if explicitly { dismissedCall = nil }
        let selection = textView.selectedRange()
        let string = textStorage.mutableString
        guard selection.length == 0 else { return hidePanel() }

        let call = CompletionEngine.enclosingCall(in: string, caret: selection.location)
        if call?.nameRange.location != dismissedCall { dismissedCall = nil }

        var prefixRange = CompletionEngine.prefixRange(in: string, caret: selection.location)
        // Argument names are short (`h`, `r`, `d`); don't cover the help with a list for one letter.
        if !explicitly, call != nil, let range = prefixRange, range.length < 2,
            string.substring(with: range) != "$"
        {
            prefixRange = nil
        }
        if isTypingInCommentOrString(selection.location) { prefixRange = nil }

        let context = prefixRange.map {
            CompletionContext(
                prefix: string.substring(with: $0),
                text: string.copy() as! String,
                caret: selection.location
            )
        }
        let requested = version
        let caret = selection.location
        let engine = completionEngine
        completionTask = Task { [weak self] in
            var items: [Symbol] = []
            if let context { items = await engine.completions(for: context) }
            var help: Symbol?
            if items.isEmpty, let call {
                help = await engine.symbol(
                    named: call.name,
                    context: CompletionContext(prefix: call.name, text: "", caret: caret)
                )
            }
            guard !Task.isCancelled, let self, requested == self.version,
                self.textView.selectedRange().location == caret
            else { return }
            if !items.isEmpty, let prefixRange {
                self.showPanel(.list(items), anchoredAt: prefixRange)
            } else if let help, let call, self.dismissedCall != call.nameRange.location {
                self.showPanel(.help(help), anchoredAt: call.nameRange)
            } else {
                self.hidePanel()
            }
        }
    }

    /// Like `isInCommentOrString`, but usable before the parser has caught up with
    /// the character just typed.
    private func isTypingInCommentOrString(_ offset: Int) -> Bool {
        if let tree = snapshot?.tree, snapshot?.version == version {
            return SyntaxAnalysis.isInCommentOrString(at: offset, in: tree)
        }
        let string = textStorage.mutableString
        let start = string.lineRange(for: NSRange(location: offset, length: 0)).location
        let before = string.substring(with: NSRange(location: start, length: offset - start))
        return before.contains("//") || AutoPair.hasOpenQuote(in: string, before: offset)
    }

    private enum PanelContent {
        case list([Symbol])
        case help(Symbol)
    }

    private func showPanel(_ content: PanelContent, anchoredAt range: NSRange) {
        guard let window = textView.window else { return }
        hideHoverDocumentation()
        completionRange = range
        diagnosticPopover.close()
        let anchor = textView.firstRect(forCharacterRange: range, actualRange: nil)
        switch content {
        case .list(let items):
            completionPanel.show(items: items, anchor: anchor, parent: window, theme: theme)
        case .help(let symbol):
            completionPanel.showHelp(
                symbol,
                anchor: anchor,
                parent: window,
                theme: theme,
                showsPreview: false
            )
        }
    }

    private func hidePanel() {
        completionPanel.hide()
    }

    /// Closes the panel and cancels anything on its way.
    func hideCompletions() {
        completionTask?.cancel()
        hidePanel()
    }

    /// Escape: keeps help for this call closed until the caret leaves it.
    private func dismissCompletions() {
        let caret = textView.selectedRange().location
        dismissedCall =
            CompletionEngine.enclosingCall(in: textStorage.mutableString, caret: caret)?
            .nameRange.location
        hideCompletions()
    }

    func acceptCompletion() {
        let caret = textView.selectedRange().location
        guard !completionPanel.model.isHelpOnly, let symbol = completionPanel.model.selected,
            let range = CompletionEngine.prefixRange(in: textStorage.mutableString, caret: caret)
        else { return hideCompletions() }
        hideCompletions()

        let next = caret < textStorage.length ? textStorage.mutableString.character(at: caret) : 0
        let addParentheses = symbol.isCallable && next != 0x28
        textView.insertText(symbol.name + (addParentheses ? "()" : ""), replacementRange: range)
        if addParentheses {
            let end = range.location + symbol.name.utf16.count
            textView.setSelectedRange(NSRange(location: end + (symbol.takesArguments ? 1 : 2), length: 0))
            if symbol.takesArguments {
                autoClosers.insert(end + 1)
                requestCompletions(explicitly: false)
            }
        }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let cancel = #selector(NSResponder.cancelOperation(_:))
        let complete = #selector(NSStandardKeyBindingResponding.complete(_:))
        guard completionPanel.isVisible else {
            if selector == cancel {
                if diagnosticPopover.isShown {
                    diagnosticPopover.close()
                } else {
                    requestCompletions(explicitly: true)
                }
                return true
            }
            return false
        }
        if selector == cancel || selector == complete {
            dismissCompletions()
            return true
        }
        // Help alone takes no keys: arrows, Tab and Return keep editing.
        guard !completionPanel.model.isHelpOnly else { return false }
        switch selector {
        case #selector(NSResponder.moveUp(_:)):
            completionPanel.model.move(by: -1)
        case #selector(NSResponder.moveDown(_:)):
            completionPanel.model.move(by: 1)
        case #selector(NSResponder.insertTab(_:)):
            acceptCompletion()
        case #selector(NSResponder.insertNewline(_:)):
            // Return on a fully typed name should still break the line.
            let typed = CompletionEngine.prefixRange(
                in: textStorage.mutableString,
                caret: textView.selectedRange().location
            ).map { textStorage.mutableString.substring(with: $0) }
            if typed == completionPanel.model.selected?.name {
                hideCompletions()
                return false
            }
            acceptCompletion()
        default:
            return false
        }
        return true
    }

    // MARK: Folding

    struct FoldControl {
        var hidden: NSRange
        var isCollapsed: Bool
    }

    func fold(onLine line: Int) -> FoldControl? {
        if let collapsed = folding.collapsed.first(where: { lines.line(at: $0.location) == line }) {
            return FoldControl(hidden: collapsed, isCollapsed: true)
        }
        guard let fold = folding.available[line], NSMaxRange(fold.hidden) <= textStorage.length else {
            return nil
        }
        return FoldControl(hidden: fold.hidden, isCollapsed: false)
    }

    func toggleFold(onLine line: Int) {
        guard let control = fold(onLine: line) else { return }
        if control.isCollapsed {
            expand(control.hidden)
        } else {
            collapse(control.hidden)
        }
    }

    func collapse(_ range: NSRange) {
        hideCompletions()
        let selection = textView.selectedRange()
        folding.collapse(range)
        if NSMaxRange(selection) > range.location, selection.location < NSMaxRange(range) {
            textView.setSelectedRange(NSRange(location: range.location, length: 0))
        }
        foldingChanged(in: range)
    }

    func expand(_ range: NSRange) {
        folding.expand(range)
        foldingChanged(in: range)
    }

    /// Opens every fold hiding the character at `offset`.
    private func reveal(_ offset: Int) {
        while let range = folding.hiddenRange(containing: offset) { expand(range) }
    }

    private func foldingChanged(in range: NSRange) {
        invalidateLayout(range)
        minimap.invalidateRows()
        updateViewport()
        redraw()
    }

    private func invalidateLayout(_ range: NSRange) {
        let string = textStorage.mutableString
        let clipped = NSIntersectionRange(range, NSRange(location: 0, length: string.length))
        let whole = string.lineRange(for: clipped)
        layoutManager.invalidateGlyphs(forCharacterRange: whole, changeInLength: 0, actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: whole, actualCharacterRange: nil)
    }

    private func placeholderRect(for range: NSRange) -> NSRect? {
        guard NSMaxRange(range) <= textStorage.length,
            folding.hiddenRange(containing: range.location) == range
        else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: range.location)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let x = line.minX + layoutManager.location(forGlyphAt: glyph).x
        let origin = textView.textContainerOrigin
        return NSRect(
            x: x + origin.x + 2,
            y: line.minY + origin.y + 2,
            width: FoldingController.placeholderWidth - 4,
            height: line.height - 4
        )
    }

    func drawFoldPlaceholders(in dirtyRect: NSRect) {
        guard !folding.collapsed.isEmpty else { return }
        let visible = visibleCharacterRange()
        for range in folding.collapsed where NSLocationInRange(range.location, visible) {
            guard let rect = placeholderRect(for: range), rect.intersects(dirtyRect) else { continue }
            theme.foldPlaceholderBackground.nsColor.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: theme.fontSize - 1, weight: .bold),
                .foregroundColor: theme.foldPlaceholderText.nsColor,
            ]
            let label = "⋯" as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(
                at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                withAttributes: attributes
            )
        }
    }

    func expandFold(at point: NSPoint) -> Bool {
        for range in folding.collapsed where placeholderRect(for: range)?.contains(point) == true {
            expand(range)
            return true
        }
        return false
    }

    // MARK: Geometry

    private func visibleCharacterRange() -> NSRange {
        guard let container = textView.textContainer else { return NSRange(location: 0, length: 0) }
        var rect = textView.visibleRect
        rect.origin.x -= textView.textContainerOrigin.x
        rect.origin.y -= textView.textContainerOrigin.y
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: container)
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    /// Lines on screen and where each begins, in text view coordinates.
    func visibleLines() -> [(line: Int, rect: NSRect)] {
        let visible = visibleCharacterRange()
        let origin = textView.textContainerOrigin
        var result: [(line: Int, rect: NSRect)] = []
        var line = lines.line(at: visible.location)
        while line < lines.lineCount {
            let start = lines.start(ofLine: line)
            if start > NSMaxRange(visible) { break }
            // A line whose preceding newline is folded away shares the header's row.
            if start > 0, folding.hiddenRange(containing: start - 1) != nil {
                line += 1
                continue
            }
            let fragment: NSRect
            if start >= textStorage.length {
                fragment = layoutManager.extraLineFragmentRect
                if fragment.height == 0 { break }
            } else {
                let glyph = layoutManager.glyphIndexForCharacter(at: start)
                fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            result.append((line, fragment.offsetBy(dx: origin.x, dy: origin.y)))
            line += 1
        }
        return result
    }

    func visibleLineRange() -> ClosedRange<Int> {
        let visible = visibleCharacterRange()
        let first = lines.line(at: visible.location)
        return first...max(first, lines.line(at: max(visible.location, NSMaxRange(visible) - 1)))
    }

    /// The caret the current-line band follows: the pressed position while the
    /// pointer is down, otherwise the selection.
    var highlightedCaret: Int {
        pressedCaret ?? textView.selectedRange().location
    }

    var showsCurrentLine: Bool {
        pressedCaret != nil || textView.selectedRange().length == 0
    }

    /// Repaints everything that marks the current line, without waiting for the
    /// pointer to be released.
    func refreshCurrentLine() {
        textView.needsDisplay = true
        gutter.needsDisplay = true
        textView.displayIfNeeded()
        gutter.displayIfNeeded()
    }

    /// The whole logical line holding the caret, including wrapped rows.
    func currentLineRect() -> NSRect? {
        let caret = highlightedCaret
        let origin = textView.textContainerOrigin
        let string = textStorage.mutableString
        let range = string.lineRange(for: NSRange(location: min(caret, string.length), length: 0))
        let rect: NSRect
        if range.length == 0 {
            rect = layoutManager.extraLineFragmentRect
        } else {
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return nil }
            let first = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = layoutManager.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            rect = first.union(last)
        }
        return rect.offsetBy(dx: origin.x, dy: origin.y)
    }

    private func rects(for range: NSRange) -> [NSRect] {
        guard let container = textView.textContainer, NSMaxRange(range) <= textStorage.length,
            folding.hiddenRange(containing: range.location) == nil
        else { return [] }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let origin = textView.textContainerOrigin
        var result: [NSRect] = []
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphs,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: container
        ) { rect, _ in
            result.append(rect.offsetBy(dx: origin.x, dy: origin.y))
        }
        return result
    }

    func rect(forCharacterAt offset: Int) -> NSRect? {
        offset < textStorage.length ? rects(for: NSRange(location: offset, length: 1)).first : nil
    }

    func drawSquiggles(in dirtyRect: NSRect) {
        let all = allDiagnostics
        guard !all.isEmpty else { return }
        let visible = visibleCharacterRange()
        for diagnostic in all.sorted(by: { $0.severity < $1.severity })
        where NSIntersectionRange(diagnostic.range, visible).length > 0 {
            (diagnostic.severity == .error ? theme.error : theme.warning).nsColor.setStroke()
            for rect in rects(for: diagnostic.range) where rect.insetBy(dx: -4, dy: -4).intersects(dirtyRect)
            {
                let path = NSBezierPath()
                path.lineWidth = 1.1
                let baseline = rect.maxY - 2
                let width = max(rect.width, 6)
                var x = rect.minX
                var up = true
                path.move(to: NSPoint(x: x, y: baseline))
                while x < rect.minX + width {
                    x += 2.5
                    path.line(to: NSPoint(x: x, y: baseline + (up ? -2 : 0)))
                    up.toggle()
                }
                path.stroke()
            }
        }
    }

    func selectLine(_ line: Int) {
        textView.window?.makeFirstResponder(textView)
        let range = textStorage.mutableString.lineRange(
            for: NSRange(location: lines.start(ofLine: line), length: 0)
        )
        textView.setSelectedRange(range)
    }

    /// Scrolls so that `line` sits in the middle of the view.
    func center(line: Int) {
        let start = lines.start(ofLine: line)
        guard textStorage.length > 0 else { return }
        // Layout is lazy, so the document may not yet be as tall as the target;
        // this lays out the destination and grows it first.
        textView.scrollRangeToVisible(NSRange(location: min(start, textStorage.length), length: 0))
        let glyph = layoutManager.glyphIndexForCharacter(at: min(start, textStorage.length - 1))
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let clip = scrollView.contentView
        let maximum = max(0, textView.frame.height - clip.bounds.height)
        let y = min(maximum, max(0, fragment.midY + textView.textContainerOrigin.y - clip.bounds.height / 2))
        clip.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    @objc private func viewportChanged() {
        hideHoverDocumentation()
        repositionPanel()
        diagnosticPopover.close()
        updateViewport()
        gutter.needsDisplay = true
        minimap.needsDisplay = true
    }

    /// Keeps the panel beside its anchor, or closes it once that scrolls away.
    private func repositionPanel() {
        guard completionPanel.isVisible, let window = textView.window else { return }
        guard NSLocationInRange(completionRange.location, visibleCharacterRange()) else {
            return hideCompletions()
        }
        completionPanel.reposition(
            anchor: textView.firstRect(forCharacterRange: completionRange, actualRange: nil),
            parent: window
        )
    }

    /// Fades the minimap while the caret is beneath it, so typing stays readable.
    func updateMinimapVisibility() {
        let caret = textView.selectedRange().location
        // A newline's box runs to the edge of the view, so at the start of a line
        // there is nothing typed that could be underneath.
        guard !minimap.isHidden, textView.window != nil, caret > 0, caret <= textStorage.length,
            textStorage.mutableString.character(at: caret - 1) != 0x0A,
            let typed = rect(forCharacterAt: caret - 1)
        else {
            minimap.alphaValue = 1
            return
        }
        let covered = minimap.convert(typed, from: textView).maxX > 0
        minimap.alphaValue = covered ? 0.2 : 1
    }

    /// Asks for colors around what is on screen.
    private func updateViewport() {
        guard syntax != nil else { return }
        let visible = visibleCharacterRange()
        let margin = 4_000
        let start = max(0, visible.location - margin)
        syntax.setViewport(NSRange(location: start, length: NSMaxRange(visible) + margin - start))
    }

    private func redraw() {
        textView.needsDisplay = true
        gutter.needsDisplay = true
        minimap.needsDisplay = true
    }

    /// Blocks until queued parsing is done. For tests.
    func waitForSyntax() {
        syntax.waitUntilIdle()
    }
}
