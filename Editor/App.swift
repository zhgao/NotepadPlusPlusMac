import AppKit

final class SQLTextView: NSTextView {
    var verticalEdges: [Int] = [] { didSet { needsDisplay = true } }
    var overwriteMode = false
    private var pasting = false
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == String(UnicodeScalar(NSInsertFunctionKey)!),
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            if !event.isARepeat { NSApp.sendAction(#selector(App.toggleOverwrite(_:)), to: nil, from: self) }
            return
        }
        super.keyDown(with: event)
    }
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        guard overwriteMode, isEditable, !hasMarkedText() else {
            super.drawInsertionPoint(in: rect, color: color, turnedOn: flag)
            return
        }
        let width = (" " as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 13)]).width
        let underline = NSRect(x: rect.minX, y: isFlipped ? rect.maxY - 2 : rect.minY, width: width, height: 2)
        super.drawInsertionPoint(in: underline, color: color, turnedOn: flag)
    }
    var onDropURLs: (([URL]) -> Void)?
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        let types = super.acceptableDragTypes
        return types.contains(.fileURL) ? types : types + [.fileURL]
    }
    override func updateDragTypeRegistration() {
        super.updateDragTypeRegistration()
        if !registeredDraggedTypes.contains(.fileURL) {
            registerForDraggedTypes(registeredDraggedTypes + [.fileURL])
        }
    }
    private func fileDrag(_ sender: NSDraggingInfo) -> NSDragOperation? {
        guard sender.draggingPasteboard.availableType(from: [.fileURL]) != nil else { return nil }
        return onDropURLs != nil && sender.draggingSourceOperationMask.contains(.copy) ? .copy : []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileDrag(sender) ?? super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileDrag(sender) ?? super.draggingUpdated(sender)
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let operation = fileDrag(sender) { return operation == .copy }
        return super.prepareForDragOperation(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let operation = fileDrag(sender) else { return super.performDragOperation(sender) }
        guard operation == .copy, let onDropURLs else { return false }
        let urls = DocumentTabView.droppedFileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onDropURLs(urls)
        return true
    }
    private let documentUndoManager = UndoManager()
    override var undoManager: UndoManager? { documentUndoManager }
    let folding = FoldLayout()
    var zoomAnchor: (state: SavedViewport, selection: NSRange, revision: Int?)?
    var pendingViewport: (state: SavedViewport, legacyY: Double?, language: SyntaxLanguage, selection: NSRange, follow: Bool)?
    var onFoldChange: (() -> Void)?
    var onViewportChange: (() -> Void)?
    // Avoid touching temporary attributes across the entire buffer when none were applied.
    var hasSyntaxColors = false
    var viewportSyntax: ViewportSyntax?
    var hasSQLColors = false
    var multipleSelections: [MultiSelection.Selection]?
    var updatingMultipleSelections = false
    var composition: Composition?
    var updatingPreview = false
    var onCompositionChanged: ((Bool) -> Void)?
    override var string: String {
        willSet {
            if !updatingPreview && composition != nil { finishComposition(nil) }
            if !folding.blocks.isEmpty { installFolds([]) }
        }
    }
    var multiIndentation: (() -> IndentationSettings)?
    var multiNewline: ((Int) -> String)?
    var onMultipleIndent: ((Bool) -> Void)?
    var captureMultiBookmarks: (() -> [UUID: Int])?
    var restoreMultiBookmarks: (([UUID: Int]) -> Void)?
    var remapMultiBookmarks: ((String, [MultiSelection.Change], String) -> Void)?
    var onMultiSelectionChanged: (() -> Void)?
    var onUnsupportedMultipleCommand: (() -> Void)?
    var onMultipleStatus: ((String) -> Void)?
    var keyboardRectangle: (anchorLine: Int, anchorColumn: Int, line: Int, column: Int)?
    var columnSelectionAnchor: (text: String, position: Int)?
    var multiMetrics: (() -> TextMetrics?)?
    var multiRevision: (() -> Int)?
    var onDoubleClick: (() -> Void)?
    var onIndent: ((Bool) -> Void)?
    var onNewline: (() -> Bool)?
    var onPlainTab: (() -> Bool)?
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard isEditable else { return false }
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }
    override func setSelectedRange(_ charRange: NSRange) {
        revealFold(charRange)
        let cleared = !updatingMultipleSelections && multipleSelections != nil
        if !updatingMultipleSelections { keyboardRectangle = nil; multipleSelections = nil; needsDisplay = true }
        super.setSelectedRange(charRange)
        if cleared { onMultiSelectionChanged?() }
    }
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if !folding.hidden.isEmpty { for range in ranges { revealFold(range.rangeValue) } }
        if !updatingMultipleSelections && ranges.count > 1 { setEditingSelections(ranges.map { MultiSelection.Selection($0.rangeValue) }); return }
        if !updatingMultipleSelections { keyboardRectangle = nil; multipleSelections = nil; needsDisplay = true }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    }
    override func draw(_ dirtyRect: NSRect) {
        viewportSyntax?.schedule(self)
        super.draw(dirtyRect)
        drawVerticalEdges(dirtyRect)
        drawAdditionalSelections()
    }
    override func didChangeText() {
        if folding.needsRelayout { setFolds(folding.collapsed) }
        columnSelectionAnchor = nil
        if !updatingMultipleSelections { keyboardRectangle = nil; multipleSelections = nil; needsDisplay = true }
        super.didChangeText()
    }
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if multipleSelections != nil {
            if item.action == #selector(copy(_:)) { return hasMultipleSelectedText }
            if item.action == #selector(cut(_:)) { return isEditable && hasMultipleSelectedText }
            if item.action == #selector(paste(_:)) { return isEditable && NSPasteboard.general.availableType(from: [.string]) != nil }
        }
        return super.validateUserInterfaceItem(item)
    }
    override func mouseDown(with event: NSEvent) { if handleMultipleMouseDown(event) { return }; super.mouseDown(with: event); if event.clickCount == 2 { onDoubleClick?() } }
    override func setMarkedText(_ value: Any, selectedRange selection: NSRange, replacementRange range: NSRange) {
        guard isEditable else { return }
        guard !updatingPreview, composition != nil || multipleSelections != nil || overwriteMode else {
            super.setMarkedText(value, selectedRange: selection, replacementRange: range)
            return
        }
        guard acceptsCompositionRange(range) else {
            if composition != nil { finishComposition(nil) }
            else { clearAdditionalSelections(); super.setMarkedText(value, selectedRange: selection, replacementRange: range) }
            return
        }
        let text = (value as? NSAttributedString)?.string ?? (value as? String) ?? ""
        guard !text.isEmpty else { finishComposition(nil); return }
        if composition == nil { beginComposition() }
        let target = hasMarkedText() ? markedRange() : selectedRange()
        withPreviewUpdate { super.setMarkedText(value, selectedRange: selection, replacementRange: target) }
        composition?.preview = string
        if !hasMarkedText() { finishComposition(nil) }
    }
    func endNativeMark() { super.unmarkText() }
    override func unmarkText() {
        guard composition != nil, !updatingPreview else { super.unmarkText(); return }
        let mark = markedRange()
        let value = mark.location == NSNotFound || NSMaxRange(mark) > (string as NSString).length ? nil : (string as NSString).substring(with: mark)
        finishComposition(value)
    }
    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        if composition != nil && !updatingPreview {
            let candidate = (insertString as? NSAttributedString)?.string ?? (insertString as? String)
            finishComposition(acceptsCompositionRange(replacementRange) ? candidate : nil)
            return
        }
        if overwriteMode, !pasting, !updatingPreview, !hasMarkedText(),
           replacementRange.location == NSNotFound,
           let value = (insertString as? NSAttributedString)?.string ?? (insertString as? String),
           !value.isEmpty, value.rangeOfCharacter(from: .newlines) == nil {
            guard isEditable else { return }
            let before = editingSelections
            let targets = overwriteTargets(for: value, selections: before)
            if multipleSelections == nil {
                super.insertText(insertString, replacementRange: targets[0].range)
            } else if let plan = MultiSelection.replacing(string, selections: targets, values: Array(repeating: value, count: before.count)) {
                applyMultiple(plan, beforeSelections: before, actionName: "覆盖输入")
            }
            return
        }
        guard let selections = multipleSelections else { super.insertText(insertString, replacementRange: replacementRange); return }
        guard !hasMarkedText(), replacementRange.location == NSNotFound || replacementRange == selectedRange() else { clearAdditionalSelections(); super.insertText(insertString, replacementRange: replacementRange); return }
        let value = (insertString as? NSAttributedString)?.string ?? (insertString as? String)
        if let value { replaceMultiple(Array(repeating: value, count: selections.count)) }
    }
    override func deleteBackward(_ sender: Any?) { if multipleSelections != nil { deleteMultiple(backwards: true) } else { super.deleteBackward(sender) } }
    override func deleteForward(_ sender: Any?) { if multipleSelections != nil { deleteMultiple(backwards: false) } else { super.deleteForward(sender) } }
    override func copy(_ sender: Any?) {
        guard multipleSelections != nil else { super.copy(sender); return }
        guard hasMultipleSelectedText, let value = multipleCopyText() else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string)
    }
    override func cut(_ sender: Any?) {
        guard multipleSelections != nil else { super.cut(sender); return }
        guard isEditable, hasMultipleSelectedText else { return }; copy(sender); deleteMultiple(backwards: nil)
    }
    override func paste(_ sender: Any?) {
        pasting = true
        defer { pasting = false }
        guard multipleSelections != nil else { super.paste(sender); return }
        guard isEditable, let value = NSPasteboard.general.string(forType: .string) else { return }; pasteMultipleText(value)
    }
    override func cancelOperation(_ sender: Any?) {
        if composition != nil { finishComposition(nil); return }
        if columnSelectionAnchor != nil { columnSelectionAnchor = nil; onMultipleStatus?("列选区起点已取消") }
        else if multipleSelections != nil { clearAdditionalSelections() } else { super.cancelOperation(sender) }
    }
    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        guard isEditable else { return false }
        return super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
    }
    override func moveLeft(_ sender: Any?) { if multipleSelections != nil { moveMultipleHorizontally(backwards: true) } else { super.moveLeft(sender) } }
    override func moveRight(_ sender: Any?) { if multipleSelections != nil { moveMultipleHorizontally(backwards: false) } else { super.moveRight(sender) } }
    override func moveBackward(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.left) } else { super.moveBackward(sender) } }
    override func moveForward(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.right) } else { super.moveForward(sender) } }
    override func moveUp(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.up) } else { super.moveUp(sender) } }
    override func moveDown(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.down) } else { super.moveDown(sender) } }
    override func moveWordLeft(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordLeft) } else { super.moveWordLeft(sender) } }
    override func moveWordRight(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordRight) } else { super.moveWordRight(sender) } }
    override func moveWordBackward(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordLeft) } else { super.moveWordBackward(sender) } }
    override func moveWordForward(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordRight) } else { super.moveWordForward(sender) } }
    override func moveLeftAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.left, extend: true) } else { super.moveLeftAndModifySelection(sender) } }
    override func moveRightAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.right, extend: true) } else { super.moveRightAndModifySelection(sender) } }
    override func moveBackwardAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.left, extend: true) } else { super.moveBackwardAndModifySelection(sender) } }
    override func moveForwardAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.right, extend: true) } else { super.moveForwardAndModifySelection(sender) } }
    override func moveUpAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.up, extend: true) } else { super.moveUpAndModifySelection(sender) } }
    override func moveDownAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.down, extend: true) } else { super.moveDownAndModifySelection(sender) } }
    override func moveWordLeftAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordLeft, extend: true) } else { super.moveWordLeftAndModifySelection(sender) } }
    override func moveWordRightAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordRight, extend: true) } else { super.moveWordRightAndModifySelection(sender) } }
    override func moveWordBackwardAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordLeft, extend: true) } else { super.moveWordBackwardAndModifySelection(sender) } }
    override func moveWordForwardAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.wordRight, extend: true) } else { super.moveWordForwardAndModifySelection(sender) } }
    override func moveToBeginningOfLine(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.lineStart) } else { super.moveToBeginningOfLine(sender) } }
    override func moveToEndOfLine(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.lineEnd) } else { super.moveToEndOfLine(sender) } }
    override func moveToBeginningOfDocument(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.documentStart) } else { super.moveToBeginningOfDocument(sender) } }
    override func moveToEndOfDocument(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.documentEnd) } else { super.moveToEndOfDocument(sender) } }
    override func moveToBeginningOfLineAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.lineStart, extend: true) } else { super.moveToBeginningOfLineAndModifySelection(sender) } }
    override func moveToEndOfLineAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.lineEnd, extend: true) } else { super.moveToEndOfLineAndModifySelection(sender) } }
    override func moveToBeginningOfDocumentAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.documentStart, extend: true) } else { super.moveToBeginningOfDocumentAndModifySelection(sender) } }
    override func moveToEndOfDocumentAndModifySelection(_ sender: Any?) { if multipleSelections != nil { moveMultiple(.documentEnd, extend: true) } else { super.moveToEndOfDocumentAndModifySelection(sender) } }
    override func deleteWordBackward(_ sender: Any?) { if multipleSelections != nil { deleteMultipleWords(backwards: true) } else { super.deleteWordBackward(sender) } }
    override func deleteWordForward(_ sender: Any?) { if multipleSelections != nil { deleteMultipleWords(backwards: false) } else { super.deleteWordForward(sender) } }
    override func deleteToBeginningOfLine(_ sender: Any?) { if multipleSelections != nil { deleteMultipleToLineBoundary(backwards: true) } else { super.deleteToBeginningOfLine(sender) } }
    override func deleteToEndOfLine(_ sender: Any?) { if multipleSelections != nil { deleteMultipleToLineBoundary(backwards: false) } else { super.deleteToEndOfLine(sender) } }
    override func deleteToBeginningOfParagraph(_ sender: Any?) { if multipleSelections != nil { deleteMultipleToLineBoundary(backwards: true) } else { super.deleteToBeginningOfParagraph(sender) } }
    override func deleteToEndOfParagraph(_ sender: Any?) { if multipleSelections != nil { deleteMultipleToLineBoundary(backwards: false) } else { super.deleteToEndOfParagraph(sender) } }
    override func doCommand(by selector: Selector) {
        if multipleSelections != nil && ["transpose:", "capitalizeWord:", "uppercaseWord:", "lowercaseWord:"].contains(NSStringFromSelector(selector)) { onUnsupportedMultipleCommand?(); return }
        super.doCommand(by: selector)
    }
    override func insertTab(_ sender: Any?) {
        if let selections = multipleSelections {
            if hasMultipleSelectedText { onMultipleIndent?(false) }
            else {
                let settings = multiIndentation?() ?? IndentationSettings()
                let values = selections.map { selection -> String in
                    guard settings.useSpaces else { return "\t" }
                    let next = settings.spacesToNextStop(in: string as NSString, at: selection.range.location)
                    return String(repeating: " ", count: settings.width - (settings.width - next + selection.prefix) % settings.width)
                }
                replaceMultiple(values)
            }
        } else if selectedRange().length > 0, let onIndent { onIndent(false) } else if onPlainTab?() != true { super.insertTab(sender) }
    }
    override func insertNewline(_ sender: Any?) {
        if let selections = multipleSelections, !hasMarkedText() { replaceMultiple(selections.map { multiNewline?($0.range.location) ?? "\n" }); return }
        if hasMarkedText() || onNewline?() != true { super.insertNewline(sender) }
    }
    override func insertBacktab(_ sender: Any?) { if multipleSelections != nil { onMultipleIndent?(true) } else if let onIndent { onIndent(true) } else { super.insertBacktab(sender) } }
}

final class LineRuler: NSRulerView {
    weak var editor: NSTextView?
    weak var document: Document?
    // While the background index catches up, edits below the first visible
    // line leave its offset and line number valid.
    private var anchor: (offset: Int, row: Int)?
    private var pending: PendingRulerEdits?
    private var fallback: RulerLineIndex?
    func resetIndex() {
        pending = nil
        fallback = nil
    }
    func charactersChanged(in range: NSRange, delta: Int) {
        if let previous = document?.metrics { pending = PendingRulerEdits(previous) }
        if pending?.record(range, delta: delta) == false { pending = nil }
        fallback = nil
        if let anchor, range.location <= anchor.offset { self.anchor = nil }
    }
    private func index(for editor: NSTextView) -> RulerLineIndex {
        let length = editor.textStorage?.length
        if let current = document?.metrics, current.length == length { return RulerLineIndex(current) }
        if let fallback, fallback.length == length { return fallback }
        if let text = editor.textStorage?.mutableString, let local = pending?.index(in: text) {
            fallback = local
            return local
        }
        let fresh = TextMetrics(editor.string)
        pending = PendingRulerEdits(fresh)
        let index = RulerLineIndex(fresh)
        fallback = index
        return index
    }
    var bookmarkMenu: (() -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard point.x >= 0 && point.x < 16, let line = line(at: point.y), let editor else { return nil }
        let starts = index(for: editor)
        guard (0..<starts.count).contains(line) else { return nil }
        editor.setSelectedRange(NSRange(location: starts[line], length: 0)); editor.window?.makeFirstResponder(editor)
        return bookmarkMenu?()
    }
    init(scrollView: NSScrollView, editor: NSTextView) {
        self.editor = editor
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        ruleThickness = 64
        clientView = editor
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    private var viewportY: CGFloat { scrollView?.contentView.bounds.origin.y ?? 0 }

    func line(at rulerY: CGFloat) -> Int? {
        // Resolving an estimated glyph position can move the clip view in the
        // middle of a hit test. Never toggle a bookmark at the old coordinate.
        for _ in 0..<3 {
            let origin = viewportY
            let row = hitRow(at: rulerY, origin: origin)
            if origin == viewportY { return row }
        }
        return nil
    }
    private func hitRow(at rulerY: CGFloat, origin: CGFloat) -> Int? {
        guard let editor, let layout = editor.layoutManager, let container = editor.textContainer else { return nil }
        let y = rulerY - editor.textContainerOrigin.y + origin
        guard y >= 0 else { return nil }
        guard let text = editor.textStorage?.mutableString else { return nil }
        layout.ensureLayout(forBoundingRect: NSRect(x: 0, y: y, width: 1, height: 1), in: container)
        let extra = layout.extraLineFragmentRect
        let endsWithNewline = text.length > 0 && (text.character(at: text.length - 1) == 10 || text.character(at: text.length - 1) == 13)
        if (text.length == 0 || endsWithNewline) && extra.height > 0 && y >= extra.minY && y < extra.maxY { return index(for: editor).count - 1 }
        guard layout.numberOfGlyphs > 0 else { return nil }
        let glyph = layout.glyphIndex(for: NSPoint(x: 0, y: y), in: container)
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard y >= fragment.minY && y < fragment.maxY else { return nil }
        return index(for: editor).row(at: layout.characterIndexForGlyph(at: glyph))
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if point.x >= ruleThickness - 16, let view = editor as? SQLTextView, !view.hasMarkedText(),
           view.multipleSelections == nil, let row = line(at: point.y), view.folding.blocks[row] != nil {
            view.setFolds(view.folding.collapsed.symmetricDifference([row]))
            return
        }
        guard point.x >= 0 && point.x < 16, let line = line(at: point.y), let document else { return }
        document.bookmarks.toggle(line); needsDisplay = true
    }
    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSColor.controlBackgroundColor.setFill(); rect.fill()
        guard let editor, let layout = editor.layoutManager, let container = editor.textContainer else { return }
        guard let text = editor.textStorage?.mutableString else { return }
        let font = NSFont.monospacedSystemFont(ofSize: max(9, (editor.font?.pointSize ?? 13) - 2), weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        var offset = editor.textContainerOrigin.y - viewportY
        let folding = (editor as? SQLTextView)?.folding
        let marks = document?.bookmarks.lines ?? []
        var first = 0
        for attempt in 0..<3 {
            let visible = NSRect(x: 0, y: max(0, rect.minY - offset), width: max(1, editor.bounds.width), height: rect.height + font.pointSize)
            let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
            first = glyphs.length > 0 ? layout.characterIndexForGlyph(at: glyphs.location) : text.length
            let adjusted = editor.textContainerOrigin.y - viewportY
            if adjusted == offset { break }
            if attempt == 2 { needsDisplay = true; return }
            offset = adjusted
        }
        var current = document?.metrics.map(RulerLineIndex.init) ?? fallback
        if current == nil, let local = pending?.index(in: text) {
            fallback = local
            current = local
        }
        var row: Int, position: Int
        if first == 0 {
            row = 0
            position = 0
        } else if current == nil, let anchor, anchor.offset <= first, first - anchor.offset < 8192 {
            row = anchor.row
            position = anchor.offset
        } else {
            let metrics = current ?? index(for: editor)
            current = metrics
            row = metrics.row(at: first)
            position = metrics[row]
        }
        if position <= first { anchor = (position, row) }
        while position <= text.length {
            let last = position == text.length
            let fragment: NSRect
            if last {
                fragment = layout.extraLineFragmentRect
                if fragment.height == 0 { break }
            } else {
                fragment = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: position), effectiveRange: nil)
            }
            let y = fragment.minY + offset
            if y > rect.maxY { break }

            if fragment.maxY + offset >= rect.minY && folding?.lines.contains(row) != true {
                if let folding, folding.blocks[row] != nil {
                    let mark = folding.collapsed.contains(row) ? "⊞" : "⊟"
                    (mark as NSString).draw(at: NSPoint(x: ruleThickness - 15, y: y), withAttributes: attrs)
                }
                if marks.contains(row) {
                    NSColor.systemBlue.setFill()
                    NSBezierPath(ovalIn: NSRect(x: 3, y: y + 3, width: 7, height: 7)).fill()
                }
                let label = "\(row + 1)" as NSString
                let size = label.size(withAttributes: attrs)
                label.draw(at: NSPoint(x: ruleThickness - size.width - 19, y: y), withAttributes: attrs)
            }
            if last { break }
            if let current, current.length == text.length {
                if let folding, folding.collapsed.contains(row), let block = folding.blocks[row] { row = block.last }
                row += 1
                guard row < current.count else { break }
                position = current[row]
            } else {
                position = NSMaxRange(text.lineRange(for: NSRange(location: position, length: 0)))
                row += 1
            }
        }
        NSColor.separatorColor.setFill(); NSRect(x: ruleThickness - 1, y: rect.minY, width: 1, height: rect.height).fill()
    }
}

final class Document {
    lazy var saveWorker = LatestWorkQueue()
    var pendingSave: UUID?
    func cancelSavePreparation() {
        guard pendingSave != nil else { return }
        pendingSave = nil
        saveWorker.invalidate()
    }
    var logMonitor: LogMonitor?
    lazy var logEncodingWorker = LatestWorkQueue()
    let id = UUID()
    var lastNotifiedDiskChange: Data?
    var onBookmarkChange: (() -> Void)?
    var bookmarks = Bookmarks() { didSet { if dirty { onBookmarkChange?() } } }
    var url: URL?
    var text = ""
    var format: TextFileCodec.Format = .utf8
    var encodingWarning: String?
    var diskSnapshot: Data?
    var diskTargetURL: URL?
    var language: SyntaxLanguage = .plain
    var syntaxGeneration = 0
    let syntaxWorker = LatestWorkQueue()
    var syntaxCancellation: SearchCancellation?
    let metricsWorker = LatestWorkQueue()
    var metricsGeneration = 0
    var metrics: TextMetrics? = TextMetrics("")
    var dirty = false
    var title: String { (url?.lastPathComponent ?? "未命名") + (dirty ? " •" : "") }
}

final class App: NSObject, NSApplicationDelegate, NSTextViewDelegate, NSTabViewDelegate, NSWindowDelegate, NSMenuItemValidation, NSMenuDelegate {
    var window: NSWindow!
    let tabs = DocumentTabView()
    var documents: [Document] = []
    var editors: [NSTextView] = []
    let fileOpening = FileOpening()
    let status = NSTextField(labelWithString: "")
    let typingModeButton = NSButton(title: "INS", target: nil, action: #selector(toggleOverwrite(_:)))
    var autoIndentEnabled = true
    var appearanceSetting: EditorAppearance = .system
    var showsWhitespace = false
    var verticalEdges: [Int] = []
    let splitWorker = LatestWorkQueue()
    var splitCancellation: SearchCancellation?
    var wrapsLines = false
    var sqlHighlightEnabled = true
    var indentationSettings = IndentationSettings.load(from: .standard)
    var indentationDefaults = UserDefaults.standard
    var editorFontSize: CGFloat = 13
    private var searchPanel: SearchPanel?
    private var filesSearchPanel: FilesSearchPanel?
    let bookmarkLineWorker = LatestWorkQueue()
    var bookmarkLineGeneration = 0
    var bookmarkLineCancellation: SearchCancellation?
    var pendingBookmarkLineOperation: Int?
    var bookmarkPasteboard: BookmarkClipboard = SystemBookmarkClipboard()
    var workspaceSplit: NSSplitViewController?
    var workspaceSidebar: WorkspaceSidebar?
    var documentList: DocumentList?
    var documentListItem: NSSplitViewItem?
    var documentListObserver: NSKeyValueObservation?
    var workspaceSidebarItem: NSSplitViewItem?
    var workspaceVisibilityObserver: NSKeyValueObservation?
    var workspacePreferences: UserDefaults { viewPreferences }
    var columnEditorPanel: ColumnEditorPanel?
    var columnEditorPreferences: UserDefaults { viewPreferences }
    private var sqlCancellation: SearchCancellation?
    private let bracketWorker = LatestWorkQueue()
    private var bracketGeneration = 0
    private let commentWorker = LatestWorkQueue()
    private var commentGeneration = 0
    private let lineOrderingWorker = LatestWorkQueue()
    private var lineOrderingGeneration = 0
    let caseConversionWorker = LatestWorkQueue()
    var caseConversionGeneration = 0
    var pendingCaseConversion: Int?
    private let blankWorker = LatestWorkQueue()
    private var blankGeneration = 0
    private let searchNavigationWorker = LatestWorkQueue()
    private var searchNavigationGeneration = 0
    private let sqlWorker = LatestWorkQueue()
    private let recoveryQueue = DispatchQueue(label: "notepadmac.recovery")
    private let recoveryID = UUID().uuidString
    private var recoveryTimer: Timer?
    private var recoveryErrorReported = false
    private var recoverySessionLock: RecoverySessionLock?
    private var pendingOpenURLs: [URL] = []
    weak var startupBlank: Document?
    var recoveryDiscoveryEnabled = true
    var sessionPersistenceEnabled = true
    var sessionDirectoryOverride: URL?
    private var sessionStore: SessionStore?
    private var recoveryURL: URL? {
        (sessionDirectoryOverride ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("NotepadPlusPlusMac", isDirectory: true))?
            .appendingPathComponent("Recovery", isDirectory: true)
            .appendingPathComponent("\(recoveryID).json")
    }
    var current: Int { guard let item = tabs.selectedTabViewItem else { return 0 }; return max(0, tabs.indexOfTabViewItem(item)) }

    var recentFilesStore: RecentFilesStore?
    private var restoringSession = false
    var externalCheckRunning = false
    var externalCheckPending = false
    var deferredExternalCheck: DispatchWorkItem?
    var externalBatchHandler: (([ExternalChange]) -> ExternalChoice)?
    var fileMonitoringEnabled = false
    var externalChangeHandler: ((Document, URL, FileChangeCheck.Observation) -> Void)?
    private lazy var fileWatcher = FileSystemWatcher(auditInterval: .seconds(2), onPathsChanged: { [weak self] paths in
        DispatchQueue.main.async { [weak self] in self?.checkOpenFilesForChanges(changedPaths: paths) }
    })
    private let viewPreferences: UserDefaults

    override convenience init() {
        self.init(viewPreferences: .standard)
    }
    init(viewPreferences: UserDefaults) {
        self.viewPreferences = viewPreferences
        super.init()
        let savedSize = viewPreferences.object(forKey: "editorFontSize") as? NSNumber
        if let size = savedSize?.doubleValue, size.isFinite {
            editorFontSize = CGFloat(min(40, max(8, size)))
        }
        appearanceSetting = EditorAppearance(rawValue: viewPreferences.string(forKey: "editorAppearance") ?? "") ?? .system
        autoIndentEnabled = viewPreferences.object(forKey: "editorAutoIndent") == nil || viewPreferences.bool(forKey: "editorAutoIndent")
        showsWhitespace = viewPreferences.bool(forKey: "editorShowsWhitespace")
        let savedEdges = viewPreferences.string(forKey: "editorVerticalEdges") ?? ""
        verticalEdges = LineSplitting.parseEdges(savedEdges) ?? []
        wrapsLines = viewPreferences.bool(forKey: "editorWrapsLines")
        tabs.context = { [weak self] index in
            guard let self, self.documents.indices.contains(index) else { return nil }
            return self.documentMenu(self.documents[index].id)
        }
        tabs.onDropURLs = { [weak self] urls in self?.openDroppedURLs(urls) }
        tabs.onReorder = { [weak self] source, destination in
            self?.moveDocumentTab(from: source, to: destination)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        fileMonitoringEnabled = true
        NSApp.appearance = appearanceSetting.nativeAppearance
        if sessionPersistenceEnabled { recentFilesStore = RecentFilesStore(defaults: viewPreferences) }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Notepad++Mac"; window.contentMinSize = NSSize(width: 600, height: 400)
        window.center()
        window.delegate = self
        let stack = NSStackView()
        stack.orientation = .vertical; stack.spacing = 0
        tabs.delegate = self
        makeMenu()
        let menuRow = NSStackView(); menuRow.orientation = .horizontal; menuRow.spacing = 0; menuRow.alignment = .centerY
        if let main = NSApp.mainMenu { for item in main.items.dropFirst() { guard let submenu = item.submenu else { continue }; let button = NSPopUpButton(frame: .zero, pullsDown: true); button.bezelStyle = .texturedRounded; let popup = NSMenu(); popup.addItem(withTitle: submenu.title, action: nil, keyEquivalent: ""); for child in submenu.items { popup.addItem(child.copy() as! NSMenuItem) }; button.menu = popup; menuRow.addArrangedSubview(button) } }
        let menuContainer = NSStackView(views: [menuRow, NSView()]); menuContainer.orientation = .horizontal; menuContainer.spacing = 0
        stack.addArrangedSubview(menuContainer)
        let toolbar = NSStackView(); toolbar.orientation = .horizontal; toolbar.spacing = 4; toolbar.edgeInsets = NSEdgeInsets(top: 4, left: 7, bottom: 4, right: 7)
        let tools: [(String, String, Selector)] = [("doc.badge.plus", "新建", #selector(newDocument(_:))), ("folder", "打开", #selector(openDocument(_:))), ("square.and.arrow.down", "保存", #selector(saveDocument(_:))), ("scissors", "剪切", #selector(NSText.cut(_:))), ("doc.on.doc", "复制", #selector(NSText.copy(_:))), ("clipboard", "粘贴", #selector(NSText.paste(_:))), ("arrow.uturn.backward", "撤销", #selector(undoEditing(_:))), ("arrow.uturn.forward", "重做", #selector(redoEditing(_:))), ("magnifyingglass", "查找", #selector(showFind(_:)))]
        for (symbol, title, action) in tools { let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(), target: nil, action: action); button.bezelStyle = .texturedRounded; button.toolTip = title; button.widthAnchor.constraint(equalToConstant: 30).isActive = true; toolbar.addArrangedSubview(button) }
        let toolbarContainer = NSStackView(views: [toolbar, NSView()]); toolbarContainer.orientation = .horizontal; toolbarContainer.spacing = 0
        stack.addArrangedSubview(toolbarContainer)
        let workspaceBody = makeWorkspaceBody()
        stack.addArrangedSubview(workspaceBody)
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        status.alignment = .left
        let statusRow = makeStatusRow()
        stack.addArrangedSubview(statusRow)
        window.contentView = stack
        workspaceBody.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        statusRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16).isActive = true
        newDocument(nil)
        startupBlank = documents[current]
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if sessionPersistenceEnabled { restoreSavedSession() }
        let pending = pendingOpenURLs; pendingOpenURLs.removeAll()
        if !pending.isEmpty { openDroppedURLs(pending) }
        if recoveryDiscoveryEnabled { startRecoveryDiscovery() }
    }
    func restoreSavedSession() {
        restoringSession = true
        defer { restoringSession = false }
        guard let directory = sessionDirectoryOverride ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("NotepadPlusPlusMac", isDirectory: true) else { return }
        do { sessionStore = try SessionStore(directory: directory) }
        catch {
            let e = error as NSError
            if e.domain != NSPOSIXErrorDomain || (e.code != Int(EWOULDBLOCK) && e.code != Int(EAGAIN)) { let alert = NSAlert(error: error); alert.informativeText = "无法打开上次会话；文件不会被修改。\n\(error.localizedDescription)"; alert.runModal() }
            return
        }
        do {
            guard let session = try sessionStore?.load() else { return }
            var unavailable = 0
            let placeholder = documents.count == 1 && documents[0].url == nil && !documents[0].dirty && editors[0].string.isEmpty
            var selectedEditor: NSTextView?
            for (position, item) in session.items.enumerated() {
                if session.version == 2 && (item.draft != nil || item.path.isEmpty) {
                    if let draft = item.draft {
                        restoreDocuments([draft], associateOriginals: true)
                    } else {
                        newDocument(nil)
                        if let language = SyntaxLanguage(rawValue: item.language) { documents[current].language = language }
                    }
                    restoreEditorState(item, at: current, matchingText: true)
                    if position == session.selectedIndex { selectedEditor = editors[current] }
                    continue
                }
                guard item.path.hasPrefix("/") else { unavailable += 1; continue }
                let url = URL(fileURLWithPath: item.path)
                let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
                guard let properties = try? canonical.resourceValues(forKeys: [.isRegularFileKey]), properties.isRegularFile == true,
                      let data = try? Data(contentsOf: canonical) else { unavailable += 1; continue }
                let matches = item.bookmarkFingerprint.map { SessionFingerprint.of(data) == $0 } ?? false
                let preferred = matches ? item.encoding.flatMap(TextFileCodec.Format.init(rawValue:)) : nil
                if !documents.contains(where: { $0.diskTargetURL == canonical }) {
                    guard openBytes(data, url: url, canonical: canonical, preferred: preferred) else { unavailable += 1; continue }
                } else { continue }
                guard let index = documents.firstIndex(where: { $0.diskTargetURL == canonical }) else { unavailable += 1; continue }
                if let language = SyntaxLanguage(rawValue: item.language) { documents[index].language = language; applyIndentationStyle(to: editors[index]); scheduleSyntax(editor: editors[index], document: documents[index]) }
                restoreEditorState(item, at: index, matchingText: matches)
                if position == session.selectedIndex || (session.selectedIndex == nil && item.path == session.selectedPath) { selectedEditor = editors[index] }
            }
            if session.version == 2 && placeholder && documents.count > 1 { closeDocuments([0], confirming: { _ in true }) }
            if let selectedEditor, let index = editors.firstIndex(of: selectedEditor) { tabs.selectTabViewItem(at: index); window.makeFirstResponder(selectedEditor) }
            refresh()
            if unavailable > 0 { let alert = NSAlert(); alert.messageText = "部分上次打开的文件无法恢复"; alert.informativeText = "\(unavailable) 个文件已移动、不可读或编码无法识别。其他文件已恢复；本次不会覆盖上次的会话列表。"; alert.runModal(); sessionStore = nil }
        } catch { let alert = NSAlert(error: error); alert.informativeText = "无法读取上次会话，现有会话记录未被修改。\n\(error.localizedDescription)"; alert.runModal(); sessionStore = nil }
    }
    func restoreEditorState(_ item: SavedSession.Item, at index: Int, matchingText: Bool) {
        let editor = editors[index], text = editor.string as NSString
        let cursor = min(max(0, item.cursor), text.length)
        let start = cursor < text.length ? text.rangeOfComposedCharacterSequence(at: cursor).location : cursor
        let length = matchingText ? min(max(0, item.selectionLength ?? 0), text.length - start) : 0
        let range = NSRange(location: start, length: length)
        editor.setSelectedRange(length == 0 ? range : text.rangeOfComposedCharacterSequences(for: range))
        if matchingText, let saved = item.selections,
           let selections = saved.restore(in: text, primary: range) {
            (editor as? SQLTextView)?.setEditingSelections(selections)
        }
        editor.isEditable = item.readOnly != true
        refreshDocumentList()
        if matchingText, let lines = item.bookmarks, !lines.isEmpty {
            let count = TextMetrics(editor.string).starts.count
            documents[index].bookmarks.add(lines: Set(lines.filter { $0 >= 0 && $0 < count }))
            editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        }
        if matchingText {
            (editor as? SQLTextView)?.restoreViewport(item.viewport, legacyY: item.scrollY, language: documents[index].language)
        }
    }
    private var keepsDrafts: Bool { viewPreferences.bool(forKey: "keepDraftsOnQuit") }
    @objc func toggleKeepDrafts(_ sender: Any?) {
        viewPreferences.set(!keepsDrafts, forKey: "keepDraftsOnQuit")
    }
    var sessionSaveError: ((Error) -> Void)?
    func sessionSnapshot(includingDrafts: Bool) -> SavedSession {
        let items = documents.indices.compactMap { i -> SavedSession.Item? in
            let doc = documents[i], editor = editors[i], range = (editor as? SQLTextView)?.committedSelection ?? editor.selectedRange()
            guard includingDrafts || doc.url != nil else { return nil }
            let fingerprint = doc.dirty ? nil : doc.diskSnapshot.map(SessionFingerprint.of)
            var item = SavedSession.Item(path: doc.url?.path ?? "", cursor: range.location, language: doc.language.rawValue, bookmarks: doc.bookmarks.lines.sorted(), bookmarkFingerprint: fingerprint)
            item.encoding = doc.format.rawValue
            item.readOnly = !(doc.logMonitor?.wasEditable ?? editor.isEditable)
            item.selectionLength = range.length
            item.selections = (editor as? SQLTextView)?.savedSelections
            item.scrollY = Double(editor.enclosingScrollView?.contentView.bounds.minY ?? 0)
            item.viewport = (editor as? SQLTextView)?.captureViewport()
            if includingDrafts && doc.dirty { item.draft = recoveryDocument(at: i) }
            return item
        }
        let selected = documents.indices.contains(current) ? documents[current].url?.path : nil
        var session = SavedSession(version: includingDrafts ? 2 : 1, items: items, selectedPath: selected)
        if includingDrafts { session.selectedIndex = current }
        return session
    }
    private func saveSession(includingDrafts: Bool) -> Bool {
        guard let sessionStore else { return false }
        let session = sessionSnapshot(includingDrafts: includingDrafts)
        do { try sessionStore.save(session); return true }
        catch {
            if let sessionSaveError { sessionSaveError(error) }
            else {
                let alert = NSAlert(error: error)
                if includingDrafts && documents.contains(where: { $0.dirty }) {
                    alert.informativeText = "草稿写入失败，退出已取消。请先保存文档或关闭保留草稿选项。\n" + error.localizedDescription
                    alert.runModal()
                } else {
                    alert.informativeText = "会话记录写入失败。继续退出时，下次启动可能恢复旧标签和旧草稿。"
                    alert.addButton(withTitle: "取消退出")
                    alert.addButton(withTitle: "仍然退出")
                    return alert.runModal() == .alertSecondButtonReturn
                }
            }
            return false
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if window == nil { pendingOpenURLs.append(contentsOf: urls) }
        else {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            openDroppedURLs(urls)
        }
    }
    func startRecoveryDiscovery() {
        guard let url = recoveryURL else { return }
        do { recoverySessionLock = try RecoverySessionLock(snapshotURL: url) }
        catch { let alert = NSAlert(error: error); alert.informativeText = "无法安全初始化恢复备份，请及时手动保存。\n\(error.localizedDescription)"; alert.runModal(); return }
        let directory = url.deletingLastPathComponent()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let candidates = try? RecoveryStore.abandoned(in: directory), !candidates.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let alert = NSAlert(); alert.messageText = "发现未保存的恢复备份"
                alert.informativeText = "发现 \(candidates.count) 份先前会话的备份。可恢复为未命名副本，或在条件允许时选择关联原文件；恢复本身不会写入原文件。旧版本备份仍可通过文件菜单手动打开。"
                alert.addButton(withTitle: "查看备份…"); alert.addButton(withTitle: "稍后")
                if alert.runModal() == .alertFirstButtonReturn { self.restoreBackup(nil) }
            }
        }
    }
    @objc func showFind(_ sender: Any?) { editors[current].performFindPanelAction(NSMenuItem.withFindTag()) }
    @objc func showAdvancedFind(_ sender: Any?) {
        if searchPanel == nil { searchPanel = SearchPanel(defaults: viewPreferences) { [weak self] in guard let self, self.editors.indices.contains(self.current) else { return nil }; return self.editors[self.current] } }
        searchPanel?.markLines = { [weak self] editor, lines in
            guard let self, let index = self.editors.firstIndex(where: { $0 === editor }) else { return }
            self.documents[index].bookmarks.add(lines: lines)
            editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        }
        searchPanel?.allEditors = { [weak self] in self?.editors ?? [] }
        searchPanel?.replacementDocuments = { [weak self] in self?.replacementSnapshots() ?? [] }
        searchPanel?.applyReplacements = { [weak self] plan in self?.applyReplacementPlan(plan) ?? .stale }
        searchPanel?.currentDocumentID = { [weak self] in
            guard let self, self.documents.indices.contains(self.current) else { return nil }
            return self.documents[self.current].id
        }
        searchPanel?.openDocuments = { [weak self] in
            guard let self else { return [] }
            return self.documents.enumerated().map { index, document in
                BufferSearch.Document(id: document.id, title: (document.url?.path ?? "未命名（标签 \(index + 1)）") + (document.dirty ? " •" : ""), text: self.editors[index].string)
            }
        }
        searchPanel?.openResult = { [weak self] hit, cancellation, done in
            guard let self else { done(false); return }; self.openBufferSearchHit(hit, cancellation: cancellation, completion: done)
        }
        searchPanel?.selectEditor = { [weak self] editor in
            guard let self, let index = self.editors.firstIndex(where: { $0 === editor }) else { return }
            self.tabs.selectTabViewItem(at: index)
        }
        searchPanel?.show()
    }
    func replacementSnapshots() -> [BufferReplacement.Document] {
        documents.enumerated().map { index, document in
            BufferReplacement.Document(id: document.id, text: editors[index].string, editable: editors[index].isEditable,
                                       trackFolds: editors[index].hasCollapsedBlocks)
        }
    }
    func applyReplacementPlan(_ plan: BufferReplacement.Plan) -> BufferReplacement.ApplyResult {
        guard BufferReplacement.isCurrent(plan, documents: replacementSnapshots()) else { return .stale }
        var targets: [(NSTextView, BufferReplacement.Edit)] = []
        for edit in plan.edits {
            guard let index = documents.firstIndex(where: { $0.id == edit.documentID }), editors[index].isEditable,
                  editors[index].delegate === self, editors[index] is SQLTextView,
                  editors[index].string.utf8.elementsEqual(edit.original.utf8) else { return .stale }
            targets.append((editors[index], edit))
        }
        var applied = 0
        for (editor, edit) in targets {
            editor.breakUndoCoalescing()
            guard editor.applyBufferReplacement(edit) else { return .refused(appliedDocuments: applied) }
            editor.setSelectedRange(NSRange(location: min(editor.selectedRange().location, (edit.replacement as NSString).length), length: 0))
            editor.undoManager?.setActionName("跨文档全部替换")
            editor.breakUndoCoalescing()
            applied += 1
        }
        return .applied
    }
    func openBufferSearchHit(_ hit: BufferSearch.Hit, cancellation: SearchCancellation = SearchCancellation(), completion: @escaping (Bool) -> Void) {
        searchNavigationGeneration += 1
        let generation = searchNavigationGeneration
        guard let index = documents.firstIndex(where: { $0.id == hit.documentID }) else { completion(false); return }
        let editor = editors[index], snapshot = editor.string
        let selectionSnapshot = editor.editingSelectionSnapshot
        searchNavigationWorker.submit(after: 0) { [weak self, weak editor] in
            let valid = BufferSearch.canNavigate(hit, text: snapshot)
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, let editor, self.searchNavigationGeneration == generation,
                      let currentIndex = self.documents.firstIndex(where: { $0.id == hit.documentID }), self.editors[currentIndex] === editor,
                      !cancellation.isCancelled, valid, editor.string.utf16.elementsEqual(snapshot.utf16), editor.editingSelectionSnapshot == selectionSnapshot else { completion(false); return }
                self.tabs.selectTabViewItem(at: currentIndex)
                editor.setSelectedRange(hit.range); editor.scrollRangeToVisible(hit.range)
                self.window.makeKeyAndOrderFront(nil); self.window.makeFirstResponder(editor)
                completion(true)
            }
        }
    }
    @objc func showFilesSearch(_ sender: Any?) {
        if filesSearchPanel == nil {
            let panel = FilesSearchPanel(defaults: viewPreferences) { [weak self] hit in self?.openSearchHit(hit) }
            panel.openDocuments = { [weak self] in
                guard let self else { return [:] }
                var buffers: [URL: String] = [:]
                for (document, editor) in zip(self.documents, self.editors) {
                    if let url = document.diskTargetURL { buffers[url] = editor.string }
                }
                return buffers
            }
            filesSearchPanel = panel
        }
        filesSearchPanel?.show()
    }
    func openSearchHit(_ hit: FileSearchHit) {
        openFiles([hit.url], preferred: hit.preferred) { [weak self] index in self?.navigate(hit, at: index) }
    }
    private func navigate(_ hit: FileSearchHit, at index: Int) {
        let editor = editors[index]
        guard FilesSearch.canNavigate(hit, in: editor.string) else {
            let alert = NSAlert(); alert.messageText = "文件内容已改变"; alert.informativeText = "搜索结果可能已过期；请重新搜索以更新结果。"; alert.runModal(); return
        }
        tabs.selectTabViewItem(at: index); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(editor)
        editor.setSelectedRange(hit.range); editor.scrollRangeToVisible(hit.range)
    }
    func makeMenu() {
        let bar = NSMenu(); NSApp.mainMenu = bar
        let app = NSMenuItem(); bar.addItem(app); let appMenu = NSMenu(); app.submenu = appMenu
        appMenu.addItem(withTitle: "退出 Notepad++Mac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = NSMenuItem(); bar.addItem(file); let menu = NSMenu(title: "文件"); file.submenu = menu
        for (title, action, key) in [("新建", #selector(newDocument(_:)), "n"), ("打开…", #selector(openDocument(_:)), "o"), ("保存", #selector(saveDocument(_:)), "s"), ("全部保存", #selector(saveAll(_:)), ""), ("另存为…", #selector(saveAs(_:)), "S"), ("关闭标签", #selector(closeTab(_:)), "w")] { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
        menu.addItem(withTitle: "取消当前保存准备", action: #selector(cancelPreparingSave(_:)), keyEquivalent: "").target = self
        addFileActions(to: menu)
        menu.addItem(withTitle: "加载会话…", action: #selector(loadSessionFile(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "保存会话…", action: #selector(saveSessionFile(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "取消打开待处理文件", action: #selector(cancelOpening(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "打开文件夹为工作区…", action: #selector(openWorkspaceFolder(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "打开所在文件夹为工作区", action: #selector(openContainingFolderAsWorkspace(_:)), keyEquivalent: "")
        let recentItem = NSMenuItem(title: "最近打开的文件", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: "最近打开的文件")
        recentMenu.identifier = NSUserInterfaceItemIdentifier("recentFiles")
        recentMenu.delegate = self
        recentItem.submenu = recentMenu
        menu.addItem(recentItem)
        menu.addItem(withTitle: "从磁盘重新载入", action: #selector(reloadDocument(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "打印…", action: #selector(printDocument(_:)), keyEquivalent: "p")
        menu.addItem(withTitle: "关闭其他标签", action: #selector(closeOtherTabs(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "关闭全部标签", action: #selector(closeAllTabs(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "恢复未保存的备份…", action: #selector(restoreBackup(_:)), keyEquivalent: "")
        let edit = NSMenuItem(); bar.addItem(edit); let em = NSMenu(title: "编辑"); edit.submenu = em
        em.addItem(withTitle: "撤销", action: #selector(undoEditing(_:)), keyEquivalent: "z")
        em.addItem(withTitle: "重做", action: #selector(redoEditing(_:)), keyEquivalent: "Z")
        em.addItem(.separator())
        for (title, action, key) in [("剪切", #selector(NSText.cut(_:)), "x"), ("复制", #selector(NSText.copy(_:)), "c"), ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")] { em.addItem(withTitle: title, action: action, keyEquivalent: key) }
        em.addItem(withTitle: "覆盖输入模式", action: #selector(toggleOverwrite(_:)), keyEquivalent: "")
        em.addItem(withTitle: "查找与替换", action: #selector(showFind(_:)), keyEquivalent: "f")
        em.addItem(withTitle: "高级查找与正则替换…", action: #selector(showAdvancedFind(_:)), keyEquivalent: "h")
        em.addItem(withTitle: "在文件夹中查找…", action: #selector(showFilesSearch(_:)), keyEquivalent: "F")
        em.addItem(withTitle: "单词补全", action: #selector(completeCurrentWord(_:)), keyEquivalent: "")
        let comments = NSMenu(title: "注释/取消注释")
        let commentsItem = NSMenuItem(title: comments.title, action: nil, keyEquivalent: ""); commentsItem.submenu = comments; em.addItem(commentsItem)
        comments.addItem(withTitle: "切换行注释", action: #selector(toggleLineComment(_:)), keyEquivalent: "/")
        comments.addItem(withTitle: "添加行注释", action: #selector(addLineComment(_:)), keyEquivalent: "")
        comments.addItem(withTitle: "取消行注释", action: #selector(removeLineComment(_:)), keyEquivalent: "")
        comments.addItem(withTitle: "块注释", action: #selector(addBlockComment(_:)), keyEquivalent: "")
        comments.addItem(withTitle: "取消块注释", action: #selector(removeBlockComment(_:)), keyEquivalent: "")
        let columnEditor = em.addItem(withTitle: "列编辑器…", action: #selector(showColumnEditor(_:)), keyEquivalent: "c")
        columnEditor.keyEquivalentModifierMask = [.option, .shift, .command]
        let multiple = NSMenu(title: "多选区与列编辑")
        let multipleItem = NSMenuItem(title: multiple.title, action: nil, keyEquivalent: ""); multipleItem.submenu = multiple; em.addItem(multipleItem)
        let nextSelection = multiple.addItem(withTitle: "添加下一个相同文本选区", action: #selector(addNextSelection(_:)), keyEquivalent: "g"); nextSelection.keyEquivalentModifierMask = [.control, .command]
        multiple.addItem(withTitle: "选中所有相同文本", action: #selector(selectAllOccurrences(_:)), keyEquivalent: "")
        multiple.addItem(withTitle: "清除附加选区", action: #selector(clearAdditionalSelections(_:)), keyEquivalent: "")
        let column = multiple.addItem(withTitle: "开始/结束列选区", action: #selector(toggleColumnSelection(_:)), keyEquivalent: "c"); column.keyEquivalentModifierMask = [.option, .command]
        addRectangleCommands(to: multiple)
        let help = NSMenuItem(title: "⌘ 单击添加光标；⌥ 拖动选择矩形", action: nil, keyEquivalent: ""); help.isEnabled = false; multiple.addItem(help)
        em.addItem(withTitle: "跳转到匹配括号", action: #selector(goToMatchingBracket(_:)), keyEquivalent: "b")
        em.addItem(withTitle: "跳转到行…", action: #selector(goToLine(_:)), keyEquivalent: "l")
        em.addItem(withTitle: "复制行", action: #selector(duplicateLines(_:)), keyEquivalent: "d")
        em.addItem(withTitle: "删除行", action: #selector(deleteLines(_:)), keyEquivalent: "K")
        let deletion = NSMenu(title: "删除")
        let deletionItem = NSMenuItem(title: deletion.title, action: nil, keyEquivalent: ""); deletionItem.submenu = deletion; em.addItem(deletionItem)
        deletion.addItem(withTitle: "删除到行首", action: #selector(deleteToLineStart(_:)), keyEquivalent: "")
        deletion.addItem(withTitle: "删除到行尾", action: #selector(deleteToLineEnd(_:)), keyEquivalent: "")
        let cases = NSMenu(title: "转换大小写")
        let casesItem = NSMenuItem(title: cases.title, action: nil, keyEquivalent: ""); casesItem.submenu = cases; em.addItem(casesItem)
        for mode in CaseConversion.Mode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(convertSelectedCase(_:)), keyEquivalent: "")
            item.tag = mode.rawValue; cases.addItem(item)
        }
        em.addItem(withTitle: "清理全文行尾空白", action: #selector(trimTrailingWhitespace(_:)), keyEquivalent: "")
        em.addItem(withTitle: "拆分行", action: #selector(splitLines(_:)), keyEquivalent: "i")
        em.addItem(withTitle: "合并选中行", action: #selector(joinLines(_:)), keyEquivalent: "j")
        let lineMenu = NSMenu(title: "行操作")
        let lineMenuItem = NSMenuItem(title: lineMenu.title, action: nil, keyEquivalent: ""); lineMenuItem.submenu = lineMenu; em.addItem(lineMenuItem)
        for mode in LineOrdering.SortMode.allCases {
            for descending in [false, true] {
                let item = NSMenuItem(title: "按" + mode.title + (descending ? "降序排序" : "升序排序"), action: #selector(sortLines(_:)), keyEquivalent: "")
                item.tag = mode.rawValue * 2 + (descending ? 1 : 0); lineMenu.addItem(item)
            }
        }
        lineMenu.addItem(.separator())
        lineMenu.addItem(withTitle: "反转行顺序", action: #selector(reverseLineOrder(_:)), keyEquivalent: "")
        lineMenu.addItem(withTitle: "随机排列行", action: #selector(randomizeLineOrder(_:)), keyEquivalent: "")
        lineMenu.addItem(withTitle: "删除重复行", action: #selector(removeDuplicateLines(_:)), keyEquivalent: "")
        lineMenu.addItem(withTitle: "删除连续重复行", action: #selector(removeConsecutiveDuplicateLines(_:)), keyEquivalent: "")
        let blankMenu = NSMenu(title: "空白处理")
        let blankMenuItem = NSMenuItem(title: blankMenu.title, action: nil, keyEquivalent: ""); blankMenuItem.submenu = blankMenu; em.addItem(blankMenuItem)
        for operation in BlankOperations.Operation.allCases {
            let item = NSMenuItem(title: operation.title, action: #selector(performBlankOperation(_:)), keyEquivalent: "")
            item.tag = operation.rawValue
            if operation.removesLines { lineMenu.addItem(item) } else { blankMenu.addItem(item) }
        }
        let bookmarksMenu = makeBookmarkMenu()
        let bookmarksItem = NSMenuItem(title: "书签", action: nil, keyEquivalent: ""); bookmarksItem.submenu = bookmarksMenu; em.addItem(bookmarksItem)
        em.addItem(withTitle: "增加缩进", action: #selector(indentLines(_:)), keyEquivalent: "]")
        em.addItem(withTitle: "减少缩进", action: #selector(unindentLines(_:)), keyEquivalent: "[")
        for (title, action, key) in [("向上移动行", #selector(moveLinesUp(_:)), NSUpArrowFunctionKey), ("向下移动行", #selector(moveLinesDown(_:)), NSDownArrowFunctionKey)] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: String(UnicodeScalar(key)!)); item.keyEquivalentModifierMask = [.command, .option]; em.addItem(item)
        }
        let view = NSMenuItem(); bar.addItem(view); let vm = NSMenu(title: "视图"); view.submenu = vm
        vm.addItem(withTitle: "文档列表", action: #selector(toggleDocumentList(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "文件夹工作区", action: #selector(toggleWorkspace(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "在工作区定位当前文件", action: #selector(locateFileInWorkspace(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "下一个标签", action: #selector(nextTab(_:)), keyEquivalent: "}")
        vm.addItem(withTitle: "上一个标签", action: #selector(previousTab(_:)), keyEquivalent: "{")
        vm.addItem(withTitle: "标签向左移动", action: #selector(moveTabLeft(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "标签向右移动", action: #selector(moveTabRight(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "监视文件并跟随末尾", action: #selector(toggleLogMonitor(_:)), keyEquivalent: "").target = self
        vm.addItem(withTitle: "暂停跟随", action: #selector(pauseLogMonitor(_:)), keyEquivalent: "").target = self
        vm.addItem(withTitle: "只读编辑模式", action: #selector(toggleReadOnly(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "显示空白字符", action: #selector(toggleWhitespace(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "设置列边界…", action: #selector(configureVerticalEdges(_:)), keyEquivalent: "")
        vm.addItem(withTitle: "自动换行", action: #selector(toggleWrap(_:)), keyEquivalent: "")
        addFoldCommands(vm)
        vm.addItem(withTitle: "放大字体", action: #selector(zoomIn(_:)), keyEquivalent: "+")
        vm.addItem(withTitle: "缩小字体", action: #selector(zoomOut(_:)), keyEquivalent: "-")
        vm.addItem(withTitle: "恢复默认字号", action: #selector(resetZoom(_:)), keyEquivalent: "0")
        let settings = NSMenuItem(); bar.addItem(settings); let settingsMenu = NSMenu(title: "设置"); settings.submenu = settingsMenu
        let appearanceMenu = NSMenu(title: "外观")
        let appearanceItem = NSMenuItem(title: "外观", action: nil, keyEquivalent: "")
        for (index, choice) in EditorAppearance.allCases.enumerated() {
            let item = NSMenuItem(title: choice.rawValue, action: #selector(chooseEditorAppearance(_:)), keyEquivalent: "")
            item.tag = index
            appearanceMenu.addItem(item)
        }
        appearanceItem.submenu = appearanceMenu
        settingsMenu.addItem(appearanceItem)
        settingsMenu.addItem(withTitle: "退出时保留未保存标签并在启动时恢复", action: #selector(toggleKeepDrafts(_:)), keyEquivalent: "")
        settingsMenu.addItem(withTitle: "自动缩进", action: #selector(toggleAutoIndent(_:)), keyEquivalent: "")
        settingsMenu.addItem(withTitle: "当前语言缩进设置…", action: #selector(configureLanguageIndentation(_:)), keyEquivalent: "")
        settingsMenu.addItem(withTitle: "当前语言使用全局缩进", action: #selector(resetLanguageIndentation(_:)), keyEquivalent: "")
        settingsMenu.addItem(withTitle: "缩进设置…", action: #selector(configureIndentation(_:)), keyEquivalent: "")
        let sql = NSMenuItem(); bar.addItem(sql); let sm = NSMenu(title: "SQL"); sql.submenu = sm
        sm.addItem(withTitle: "列值关联高亮", action: #selector(toggleSQLHighlight(_:)), keyEquivalent: "")
        sm.addItem(withTitle: "高亮光标所在列或值", action: #selector(highlightAtCaret(_:)), keyEquivalent: "")
        let language = NSMenuItem(); bar.addItem(language); let lm = NSMenu(title: "语言"); language.submenu = lm
        for (index, value) in SyntaxLanguage.allCases.enumerated() { let item = NSMenuItem(title: value.rawValue, action: #selector(setLanguage(_:)), keyEquivalent: ""); item.tag = index; lm.addItem(item) }
        let encodingItem = NSMenuItem(); bar.addItem(encodingItem); let encodingMenu = NSMenu(title: "编码"); encodingItem.submenu = encodingMenu
        for (title, action) in [("按编码打开文件…", #selector(openWithEncoding(_:))), ("转换保存编码", #selector(convertEncoding(_:))), ("按编码重新读取", #selector(reopenEncoding(_:)))] {
            let root = NSMenuItem(title: title, action: nil, keyEquivalent: ""); let submenu = NSMenu(title: title)
            var groups = [String: NSMenu]()
            for (index, format) in TextFileCodec.Format.allCases.enumerated() {
                let item = NSMenuItem(title: TextFileCodec.label(format), action: action, keyEquivalent: "")
                item.tag = index
                guard let group = format.menuGroup else { submenu.addItem(item); continue }
                if groups[group] == nil {
                    if groups.isEmpty { submenu.addItem(.separator()) }
                    let child = NSMenu(title: group)
                    let parent = NSMenuItem(title: group, action: nil, keyEquivalent: "")
                    parent.submenu = child
                    submenu.addItem(parent)
                    groups[group] = child
                }
                groups[group]?.addItem(item)
            }
            root.submenu = submenu; encodingMenu.addItem(root)
        }
        let endingItem = NSMenuItem(); bar.addItem(endingItem); let endingMenu = NSMenu(title: "换行"); endingItem.submenu = endingMenu
        for (index, ending) in LineEnding.allCases.enumerated() { let item = NSMenuItem(title: "转换为 \(ending.rawValue)", action: #selector(convertLineEndings(_:)), keyEquivalent: ""); item.tag = index; endingMenu.addItem(item) }
    }
    @objc func convertEncoding(_ sender: NSMenuItem) {
        guard documents.indices.contains(current), TextFileCodec.Format.allCases.indices.contains(sender.tag) else { return }
        let doc = documents[current], format = TextFileCodec.Format.allCases[sender.tag]
        guard doc.logMonitor == nil, format != doc.format else { return }
        guard TextFileCodec.encode(editors[current].string, format: format) != nil else {
            let alert = NSAlert(); alert.messageText = "无法无损转换编码"; alert.informativeText = "当前文本包含目标编码无法表示的字符。"; alert.runModal(); return
        }
        doc.format = format; doc.dirty = true; refresh(); scheduleRecovery()
    }
    @objc func reopenEncoding(_ sender: NSMenuItem) {
        guard documents.indices.contains(current), TextFileCodec.Format.allCases.indices.contains(sender.tag) else { return }
        let doc = documents[current], editor = editors[current], format = TextFileCodec.Format.allCases[sender.tag]
        guard doc.logMonitor == nil else { return }
        guard let original = doc.diskSnapshot else { let alert = NSAlert(); alert.messageText = "没有原始文件可重新读取"; alert.runModal(); return }
        guard let text = TextFileCodec.decode(original, as: format) else { let alert = NSAlert(); alert.messageText = "无法按所选编码无损读取"; alert.runModal(); return }
        if doc.dirty { let alert = NSAlert(); alert.alertStyle = .warning; alert.messageText = "放弃当前未保存的更改？"; alert.informativeText = "重新读取将使用打开或上次保存时的文件内容。"; alert.addButton(withTitle: "取消"); alert.addButton(withTitle: "放弃更改"); guard alert.runModal() == .alertSecondButtonReturn else { return } }
        doc.cancelSavePreparation()
        doc.encodingWarning = nil
        editor.string = text; editor.undoManager?.removeAllActions(); doc.bookmarks.positions.removeAll(); doc.format = format; doc.dirty = TextFileCodec.encode(text, format: format) != original
        editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        scheduleSyntax(editor: editor, document: doc); scheduleMetrics(editor: editor, document: doc); clearSQLHighlight(editor); refresh(); scheduleRecovery()
    }
    @objc func convertLineEndings(_ sender: NSMenuItem) {
        guard editors.indices.contains(current), editors[current].isEditable, LineEnding.allCases.indices.contains(sender.tag) else { return }
        let editor = editors[current], old = editor.string
        let converted = LineEnding.convert(old, to: LineEnding.allCases[sender.tag])
        guard old != converted else { return }
        let range = NSRange(location: 0, length: (old as NSString).length)
        guard editor.shouldChangeText(in: range, replacementString: converted) else { return }
        editor.textStorage?.replaceCharacters(in: range, with: converted); editor.didChangeText()
    }
    @objc func toggleAutoIndent(_ sender: Any?) {
        autoIndentEnabled.toggle()
        viewPreferences.set(autoIndentEnabled, forKey: "editorAutoIndent")
    }
    @objc func chooseEditorAppearance(_ sender: NSMenuItem) {
        guard EditorAppearance.allCases.indices.contains(sender.tag) else { return }
        appearanceSetting = EditorAppearance.allCases[sender.tag]
        viewPreferences.set(appearanceSetting.rawValue, forKey: "editorAppearance")
        NSApp.appearance = appearanceSetting.nativeAppearance
        for editor in editors {
            editor.needsDisplay = true
            editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        }
    }
    @objc func undoEditing(_ sender: Any?) {
        guard editors.indices.contains(current), editors[current].isEditable else { return }
        if let view = editors[current] as? SQLTextView, view.composition != nil { view.finishComposition(nil); return }
        editors[current].undoManager?.undo()
    }
    @objc func redoEditing(_ sender: Any?) {
        guard editors.indices.contains(current), editors[current].isEditable else { return }
        if let view = editors[current] as? SQLTextView, view.composition != nil { view.finishComposition(nil); return }
        editors[current].undoManager?.redo()
    }
    @objc func toggleReadOnly(_ sender: Any?) {
        guard documents.indices.contains(current), documents[current].logMonitor == nil else { return }
        guard editors.indices.contains(current) else { return }
        (editors[current] as? SQLTextView)?.finishComposition(nil)
        editors[current].isEditable.toggle()
        refreshDocumentList()
        if documents[current].dirty { scheduleRecovery() }
        updateStatus()
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(cancelPreparingSave(_:)) {
            return documents.indices.contains(current) && documents[current].pendingSave != nil
        }
        if let enabled = validateLogAction(menuItem) { return enabled }
        if menuItem.action == #selector(saveCopy(_:)) { return documents.indices.contains(current) }
        if menuItem.action == #selector(renameFile(_:)) || menuItem.action == #selector(revealFile(_:)) ||
            menuItem.action == #selector(copyFileInfo(_:)) {
            return documents.indices.contains(current) && documents[current].url != nil
        }
        if menuItem.action == #selector(splitLines(_:)) {
            guard editors.indices.contains(current), let view = editors[current] as? SQLTextView else { return false }
            return view.isEditable && view.multipleSelections == nil && !view.hasMarkedText()
        }
        if menuItem.action == #selector(toggleOverwrite(_:)) {
            guard editors.indices.contains(current), let view = editors[current] as? SQLTextView else { return false }
            menuItem.state = view.overwriteMode ? .on : .off
            return view.isEditable && !view.hasMarkedText()
        }
        if menuItem.action == #selector(extendRectangle(_:)) {
            guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView else { return false }
            return editor.canExtendRectangle
        }
        if menuItem.action == #selector(saveSessionFile(_:)) { return documents.contains { $0.url != nil } }
        if menuItem.action == #selector(cancelOpening(_:)) { return fileOpening.active != nil }
        if menuItem.action == #selector(changeFold(_:)) {
            guard editors.indices.contains(current), let view = editors[current] as? SQLTextView else { return false }
            return !view.folding.blocks.isEmpty && view.multipleSelections == nil && !view.hasMarkedText()
        }
        if menuItem.action == #selector(toggleKeepDrafts(_:)) { menuItem.state = keepsDrafts ? .on : .off; return true }
        if menuItem.action == #selector(toggleDocumentList(_:)) { menuItem.state = documentListItem?.isCollapsed == false ? .on : .off }
        if menuItem.action == #selector(toggleWorkspace(_:)) { menuItem.state = workspaceSidebarItem?.isCollapsed == false ? .on : .off }
        if [#selector(openContainingFolderAsWorkspace(_:)), #selector(locateFileInWorkspace(_:))].contains(menuItem.action) { return documents.indices.contains(current) && documents[current].url != nil }
        if menuItem.action == #selector(sortLines(_:)), editors.indices.contains(current),
           let editor = editors[current] as? SQLTextView, editor.multipleSelections != nil {
            return editor.isEditable && editor.canSortRectangle
        }
        if editors.indices.contains(current), (editors[current] as? SQLTextView)?.multipleSelections != nil, unsupportedMultipleAction(menuItem.action) { return false }

        if [#selector(showColumnEditor(_:)), #selector(deleteToLineStart(_:)), #selector(deleteToLineEnd(_:))].contains(menuItem.action) {
            return editors.indices.contains(current) && editors[current].isEditable
        }
        if menuItem.action == #selector(performBlankOperation(_:)) {
            return BlankOperations.Operation(rawValue: menuItem.tag) != nil && editors.indices.contains(current) && editors[current].isEditable
        }
        if [#selector(sortLines(_:)), #selector(reverseLineOrder(_:)), #selector(randomizeLineOrder(_:)), #selector(removeDuplicateLines(_:)), #selector(removeConsecutiveDuplicateLines(_:))].contains(menuItem.action) {
            return editors.indices.contains(current) && editors[current].isEditable
        }
        if [#selector(toggleLineComment(_:)), #selector(addLineComment(_:)), #selector(removeLineComment(_:)), #selector(addBlockComment(_:)), #selector(removeBlockComment(_:))].contains(menuItem.action) {
            return editors.indices.contains(current) && editors[current].isEditable && CommentOperations.linePrefix(for: documents[current].language) != nil
        }
        if menuItem.action == #selector(chooseEditorAppearance(_:)), EditorAppearance.allCases.indices.contains(menuItem.tag) {
            menuItem.state = appearanceSetting == EditorAppearance.allCases[menuItem.tag] ? .on : .off
        }
        if menuItem.action == #selector(undoEditing(_:)) {
            return editors.indices.contains(current) && editors[current].isEditable && editors[current].undoManager?.canUndo == true
        }
        if menuItem.action == #selector(redoEditing(_:)) {
            return editors.indices.contains(current) && editors[current].isEditable && editors[current].undoManager?.canRedo == true
        }
        if menuItem.action == #selector(toggleReadOnly(_:)), editors.indices.contains(current) {
            menuItem.state = editors[current].isEditable ? .off : .on
        }
        if menuItem.action == #selector(cancelBookmarkLineOperation(_:)) { return pendingBookmarkLineOperation != nil }
        if menuItem.action == #selector(copyBookmarkedLines(_:)) { return documents.indices.contains(current) && !documents[current].bookmarks.lines.isEmpty }
        if [#selector(cutBookmarkedLines(_:)), #selector(removeBookmarkedLines(_:)), #selector(pasteBookmarkedLines(_:))].contains(menuItem.action) {
            return documents.indices.contains(current) && editors[current].isEditable && !documents[current].bookmarks.lines.isEmpty && (menuItem.action != #selector(pasteBookmarkedLines(_:)) || bookmarkPasteboard.readString() != nil)
        }
        if menuItem.action == #selector(removeUnbookmarkedLines(_:)) { return editors.indices.contains(current) && editors[current].isEditable }
        if [#selector(convertSelectedCase(_:)), #selector(uppercaseSelection(_:)), #selector(lowercaseSelection(_:))].contains(menuItem.action) {
            return editors.indices.contains(current) && editors[current].isEditable && (editors[current] as? SQLTextView)?.hasMultipleSelectedText == true && (menuItem.action != #selector(convertSelectedCase(_:)) || CaseConversion.Mode(rawValue: menuItem.tag) != nil)
        }
        if menuItem.action == #selector(toggleAutoIndent(_:)) { menuItem.state = autoIndentEnabled ? .on : .off }
        if menuItem.action == #selector(reloadDocument(_:)) {
            return documents.indices.contains(current) && documents[current].url != nil
        }
        if menuItem.action == #selector(moveTabLeft(_:)) { return current > 0 }
        if menuItem.action == #selector(moveTabRight(_:)) { return current + 1 < documents.count }
        if menuItem.action == #selector(toggleWhitespace(_:)) { menuItem.state = showsWhitespace ? .on : .off }
        if menuItem.action == #selector(toggleWrap(_:)) { menuItem.state = wrapsLines ? .on : .off }
        if menuItem.action == #selector(toggleSQLHighlight(_:)) { menuItem.state = sqlHighlightEnabled ? .on : .off }
        if menuItem.action == #selector(setLanguage(_:)), documents.indices.contains(current), SyntaxLanguage.allCases.indices.contains(menuItem.tag) { menuItem.state = documents[current].language == SyntaxLanguage.allCases[menuItem.tag] ? .on : .off }
        return true
    }
    @objc func setLanguage(_ sender: NSMenuItem) {
        guard documents.indices.contains(current), SyntaxLanguage.allCases.indices.contains(sender.tag) else { return }
        documents[current].language = SyntaxLanguage.allCases[sender.tag]
        if documents[current].dirty { scheduleRecovery() }
        applyIndentationStyle(to: editors[current])
        scheduleSyntax(editor: editors[current], document: documents[current]); updateStatus()
    }
    private static let syntaxLimit = 500_000
    static let foldLimit = 2_000_000
    // Wrapped lines and collapsed blocks require consistent geometry above the viewport.
    // For large unwrapped documents AppKit can lay out distant runs independently.
    private func updateLayoutMode(_ editor: NSTextView) {
        guard let layout = editor.layoutManager, let storage = editor.textStorage else { return }
        let sparse = !wrapsLines && storage.length > Self.syntaxLimit && !editor.hasCollapsedBlocks
        if layout.allowsNonContiguousLayout != sparse { layout.allowsNonContiguousLayout = sparse }
    }
    func scheduleSyntax(editor: NSTextView, document: Document) {
        document.syntaxGeneration += 1
        document.syntaxWorker.invalidate()
        document.syntaxCancellation?.cancel()
        let generation = document.syntaxGeneration, text = editor.string, language = document.language
        let length = (text as NSString).length
        if let view = editor as? SQLTextView, view.folding.language != language || length > Self.foldLimit {
            view.installFolds([])
            view.folding.language = language
        }
        updateLayoutMode(editor)
        guard let layout = editor.layoutManager else { return }
        (editor as? SQLTextView)?.viewportSyntax = nil
        if (editor as? SQLTextView)?.hasSyntaxColors != false {
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: length))
            (editor as? SQLTextView)?.hasSyntaxColors = false
        }
        guard language != .plain, length <= Self.foldLimit else { return }
        let viewportOnly = length > Self.syntaxLimit
        let cancellation = SearchCancellation()
        document.syntaxCancellation = cancellation
        document.syntaxWorker.submit(after: viewportOnly ? 0.3 : 0.15) { [weak editor, weak document] in
            guard !cancellation.isCancelled else { return }
            let structure = SyntaxHighlighter.tokens(in: text, language: language, cancellation: cancellation)
            guard !cancellation.isCancelled else { return }
            let blocks = FoldBlock.parse(text, language: language, tokens: structure, cancellation: cancellation)
            guard !cancellation.isCancelled else { return }
            let viewport = viewportOnly && !structure.isEmpty ? ViewportSyntax(structure) : nil
            let tokens = viewportOnly ? [] : structure
            DispatchQueue.main.async { [weak editor, weak document] in
                guard let editor, let document, document.syntaxGeneration == generation, editor.string.utf16.elementsEqual(text.utf16), let layout = editor.layoutManager else { return }
                (editor as? SQLTextView)?.installFolds(blocks)
                (editor as? SQLTextView)?.restoreParsedFolds(language: language)
                if let viewport, let view = editor as? SQLTextView {
                    view.viewportSyntax = viewport
                    viewport.schedule(view)
                    return
                }
                (editor as? SQLTextView)?.hasSyntaxColors = !tokens.isEmpty
                for token in tokens {
                    layout.addTemporaryAttribute(.foregroundColor, value: token.kind.color, forCharacterRange: token.range)
                }
            }
        }
    }
    func clearSQLHighlight(_ editor: NSTextView) {
        sqlCancellation?.cancel()
        sqlCancellation = nil
        sqlWorker.invalidate()
        guard let layout = editor.layoutManager, let storage = editor.textStorage else { return }
        guard (editor as? SQLTextView)?.hasSQLColors != false else { return }
        (editor as? SQLTextView)?.hasSQLColors = false
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: storage.length))
    }
    func highlightSQL(_ editor: NSTextView, allowValue: Bool) {
        guard editors.indices.contains(current), editors[current] === editor else { return }
        clearSQLHighlight(editor)
        guard sqlHighlightEnabled, editor.layoutManager != nil, let length = editor.textStorage?.length,
              length > 0, length <= 2_000_000 else { return }
        let selection = editor.selectedRange()
        let snapshot = editor.string
        let token = SearchCancellation()
        sqlCancellation = token
        // Coalesce selection notifications for roughly one 60 Hz frame.
        // The latest-only queue and cancellation checks discard stale work.
        sqlWorker.submit(after: 0.016) { [weak self, weak editor] in
            guard let match = SQLColumnHighlighter.match(snapshot, position: selection.location,
                    allowValue: allowValue, isCancelled: { token.isCancelled }), !token.isCancelled else { return }
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, let editor else { return }
                self.applySQLHighlight(match, to: editor, selection: selection, token: token, offset: 0)
            }
        }
    }
    // Yield between batches so a new click or edit can interrupt a very large INSERT.
    private func applySQLHighlight(_ match: SQLColumnHighlighter.Match, to editor: NSTextView,
                                   selection: NSRange, token: SearchCancellation, offset: Int) {
        guard sqlCancellation === token, sqlHighlightEnabled, editors.indices.contains(current),
              editors[current] === editor, editor.selectedRange() == selection,
              let layout = editor.layoutManager, let length = editor.textStorage?.length,
              NSMaxRange(match.column) <= length, let last = match.values.last, NSMaxRange(last) <= length else { return }
        if offset == 0 {
            (editor as? SQLTextView)?.hasSQLColors = true
            layout.addTemporaryAttribute(.backgroundColor, value: NSColor.systemBlue.withAlphaComponent(0.35), forCharacterRange: match.column)
        }
        let end = min(offset + 128, match.values.count)
        let color = NSColor.systemOrange.withAlphaComponent(0.4)
        for range in match.values[offset..<end] {
            layout.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
        }
        if end < match.values.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) { [weak self, weak editor] in
                guard let self, let editor else { return }
                self.applySQLHighlight(match, to: editor, selection: selection, token: token, offset: end)
            }
        }
    }
    @objc func toggleSQLHighlight(_ sender: Any?) { sqlHighlightEnabled.toggle(); for editor in editors { clearSQLHighlight(editor) }; if sqlHighlightEnabled && !editors.isEmpty { highlightSQL(editors[current], allowValue: false) } }
    @objc func highlightAtCaret(_ sender: Any?) { guard !editors.isEmpty else { return }; highlightSQL(editors[current], allowValue: true) }
    func applyWrap(to editor: NSTextView) {
        guard let scroll = editor.enclosingScrollView, let container = editor.textContainer else { return }
        updateLayoutMode(editor)
        editor.isHorizontallyResizable = !wrapsLines
        if !wrapsLines { editor.maxSize = NSSize(width: 10_000_000, height: 10_000_000) }
        scroll.hasHorizontalScroller = !wrapsLines
        container.widthTracksTextView = wrapsLines
        container.containerSize = NSSize(width: wrapsLines ? scroll.contentSize.width : CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        if wrapsLines { editor.setFrameSize(NSSize(width: scroll.contentSize.width, height: max(editor.frame.height, scroll.contentSize.height))) }
        else { editor.setFrameSize(NSSize(width: max(editor.frame.width, scroll.contentSize.width), height: editor.frame.height)) }
        scroll.verticalRulerView?.needsDisplay = true
    }
    @objc func toggleWhitespace(_ sender: Any?) {
        showsWhitespace.toggle()
        viewPreferences.set(showsWhitespace, forKey: "editorShowsWhitespace")
        for editor in editors {
            editor.layoutManager?.showsInvisibleCharacters = showsWhitespace
            editor.needsDisplay = true
        }
    }
    func setVerticalEdges(_ edges: [Int]) {
        verticalEdges = edges
        viewPreferences.set(edges.map(String.init).joined(separator: " "), forKey: "editorVerticalEdges")
        for case let view as SQLTextView in editors { view.verticalEdges = edges }
    }
    @objc func toggleWrap(_ sender: Any?) { wrapsLines.toggle(); viewPreferences.set(wrapsLines, forKey: "editorWrapsLines"); for editor in editors { applyWrap(to: editor) } }
    func setEditorFontSize(_ size: CGFloat) {
        guard size.isFinite else { return }
        editorFontSize = min(40, max(8, size))
        viewPreferences.set(Double(editorFontSize), forKey: "editorFontSize")
        for (index, editor) in editors.enumerated() {
            let view = editor as? SQLTextView
            view?.zoomAnchor = nil
            let before = view?.captureViewport()
            let y = editor.enclosingScrollView?.contentView.bounds.minY
            editor.font = .monospacedSystemFont(ofSize: editorFontSize, weight: .regular)
            applyIndentationStyle(to: editor)
            if documents.indices.contains(index) { updateRuler(editor: editor, document: documents[index]) }
            if let before, let view, view.composition == nil {
                view.scrollToSnapshot(before, legacyY: y.map { Double($0) })
                view.zoomAnchor = (before, view.selectedRange(), view.multiRevision?())
            }
        }
    }
    func resolvedIndentation(for editor: NSTextView) -> IndentationSettings {
        guard let index = editors.firstIndex(of: editor) else { return indentationSettings }
        return IndentationSettings.languageOverride(documents[index].language.rawValue, from: indentationDefaults) ?? indentationSettings
    }
    func setLanguageIndentation(_ settings: IndentationSettings?, for language: SyntaxLanguage) {
        IndentationSettings.setLanguageOverride(settings, language: language.rawValue, defaults: indentationDefaults)
        for (index, editor) in editors.enumerated() where documents[index].language == language { applyIndentationStyle(to: editor) }
    }
    @objc func configureLanguageIndentation(_ sender: Any?) {
        guard documents.indices.contains(current) else { return }
        showIndentationSettings(language: documents[current].language)
    }
    @objc func resetLanguageIndentation(_ sender: Any?) {
        guard documents.indices.contains(current) else { return }
        setLanguageIndentation(nil, for: documents[current].language)
    }
    func applyIndentationStyle(to editor: NSTextView) {
        let selections = (editor as? SQLTextView)?.multipleSelections
        let font = editor.font ?? .monospacedSystemFont(ofSize: editorFontSize, weight: .regular)
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: font]).width
        let style = NSMutableParagraphStyle(); style.tabStops = []; style.defaultTabInterval = spaceWidth * CGFloat(resolvedIndentation(for: editor).width)
        editor.defaultParagraphStyle = style
        if let storage = editor.textStorage, storage.length > 0 { storage.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: storage.length)) }
        var typing = editor.typingAttributes; typing[.paragraphStyle] = style; editor.typingAttributes = typing
        if let selections { (editor as? SQLTextView)?.setEditingSelections(selections) }
    }
    func setIndentationSettings(_ settings: IndentationSettings) {
        indentationSettings = settings; settings.save(to: indentationDefaults)
        for editor in editors { applyIndentationStyle(to: editor) }
    }
    @objc func configureIndentation(_ sender: Any?) { showIndentationSettings(language: nil) }
    private func showIndentationSettings(language: SyntaxLanguage?) {
        let settings = language.flatMap { IndentationSettings.languageOverride($0.rawValue, from: indentationDefaults) } ?? indentationSettings
        let alert = NSAlert(); alert.messageText = language.map { $0.rawValue + " 缩进设置" } ?? "全局缩进设置"
        let field = NSTextField(string: "\(settings.width)"); field.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let checkbox = NSButton(checkboxWithTitle: "使用空格代替制表符", target: nil, action: nil); checkbox.state = settings.useSpaces ? .on : .off
        let stack = NSStackView(views: [NSStackView(views: [NSTextField(labelWithString: "缩进宽度（1–16）："), field]), checkbox]); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.frame = NSRect(x: 0, y: 0, width: 300, height: 60)
        alert.accessoryView = stack; alert.addButton(withTitle: "确定"); alert.addButton(withTitle: "取消"); alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let width = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)), (1...16).contains(width) else { let invalid = NSAlert(); invalid.messageText = "请输入 1 到 16 之间的整数"; invalid.runModal(); return }
        let chosen = IndentationSettings(width: width, useSpaces: checkbox.state == .on)
        if let language { setLanguageIndentation(chosen, for: language) } else { setIndentationSettings(chosen) }
    }
    func updateRuler(editor: NSTextView, document: Document) {
        guard let ruler = editor.enclosingScrollView?.verticalRulerView else { return }
        if document.metrics != nil { (ruler as? LineRuler)?.resetIndex() }
        let digits = String(document.metrics?.starts.count ?? 1).count
        let font = NSFont.monospacedSystemFont(ofSize: max(9, (editor.font?.pointSize ?? 13) - 2), weight: .regular)
        let width = (String(repeating: "9", count: digits) as NSString).size(withAttributes: [.font: font]).width + 38
        ruler.ruleThickness = max(64, ceil(width)); ruler.needsDisplay = true
    }
    @objc func zoomIn(_ sender: Any?) { setEditorFontSize(editorFontSize + 1) }
    @objc func zoomOut(_ sender: Any?) { setEditorFontSize(editorFontSize - 1) }
    @objc func resetZoom(_ sender: Any?) { setEditorFontSize(13) }
    @objc func duplicateLines(_ sender: Any?) { guard editors.indices.contains(current), allowSingleSelectionCommand(editors[current]) else { return }; let editor = editors[current]; LineEditor.apply(LineOperations.duplicate(editor.string, selection: editor.selectedRange()), to: editor) }
    @objc func deleteLines(_ sender: Any?) { guard editors.indices.contains(current), allowSingleSelectionCommand(editors[current]) else { return }; let editor = editors[current]; LineEditor.apply(LineOperations.delete(editor.string, selection: editor.selectedRange()), to: editor) }
    func menuWillOpen(_ menu: NSMenu) {
        guard menu.identifier?.rawValue == "recentFiles" else { return }
        menu.removeAllItems()
        let paths = recentFilesStore?.paths ?? []
        if paths.isEmpty {
            let item = NSMenuItem(title: "没有最近文件", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        for path in paths {
            let item = NSMenuItem(title: path, action: #selector(openRecentFile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = path
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let clear = NSMenuItem(title: "清空最近文件列表", action: #selector(clearRecentFileHistory(_:)), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)
    }
    @objc func openRecentFile(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        openFiles([URL(fileURLWithPath: path)])
    }
    @objc func clearRecentFileHistory(_ sender: Any?) { recentFilesStore?.clear() }
    func noteRecentFile(_ url: URL) {
        if !restoringSession { recentFilesStore?.note(url) }
    }
    @objc func trimTrailingWhitespace(_ sender: Any?) {
        guard editors.indices.contains(current), allowSingleSelectionCommand(editors[current]) else { return }
        let editor = editors[current]
        LineEditor.apply(LineOperations.trimTrailingWhitespace(editor.string, selection: editor.selectedRange()), to: editor)
    }
    @objc func uppercaseSelection(_ sender: Any?) { changeSelectedCase(uppercase: true) }
    @objc func lowercaseSelection(_ sender: Any?) { changeSelectedCase(uppercase: false) }
    func changeSelectedCase(uppercase: Bool) {
        applyCaseConversion(uppercase ? .uppercase : .lowercase)
    }
    @objc func joinLines(_ sender: Any?) { guard editors.indices.contains(current), allowSingleSelectionCommand(editors[current]) else { return }; let editor = editors[current]; LineEditor.apply(LineOperations.join(editor.string, selection: editor.selectedRange()), to: editor) }
    @objc func toggleBookmark(_ sender: Any?) { guard editors.indices.contains(current) else { return }; let editor = editors[current]; let line = TextMetrics(editor.string).lineNumber(at: editor.selectedRange().location) - 1; documents[current].bookmarks.toggle(line); editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true }
    @objc func copyBookmarkedLines(_ sender: Any?) { applyBookmarkLineOperation(.copy) }
    @objc func invertBookmarks(_ sender: Any?) {
        guard editors.indices.contains(current) else { return }
        documents[current].bookmarks.invert(in: editors[current].string)
        editors[current].enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }
    @objc func clearBookmarks(_ sender: Any?) { guard editors.indices.contains(current) else { return }; documents[current].bookmarks.positions.removeAll(); editors[current].enclosingScrollView?.verticalRulerView?.needsDisplay = true }
    @objc func nextBookmark(_ sender: Any?) { navigateBookmark(backwards: false) }
    @objc func previousBookmark(_ sender: Any?) { navigateBookmark(backwards: true) }
    func navigateBookmark(backwards: Bool) { guard editors.indices.contains(current) else { return }; let editor = editors[current], metrics = TextMetrics(editor.string); guard let line = documents[current].bookmarks.next(after: metrics.lineNumber(at: editor.selectedRange().location) - 1, backwards: backwards), metrics.starts.indices.contains(line) else { return }; let range = NSRange(location: metrics.starts[line], length: 0); editor.setSelectedRange(range); editor.scrollRangeToVisible(range); window.makeFirstResponder(editor) }
    func restoreBookmarks(_ positions: [UUID: Int], document: Document, editor: NSTextView) {
        let current = document.bookmarks.positions
        editor.undoManager?.registerUndo(withTarget: self) { target in target.restoreBookmarks(current, document: document, editor: editor) }
        for (id, line) in positions where document.bookmarks.positions[id] != nil { document.bookmarks.positions[id] = line }
        editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }
    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if (textView as? SQLTextView)?.updatingPreview == true { return true }
        (textView as? SQLTextView)?.folding.acceptReplacement()
        guard let i = editors.firstIndex(of: textView), let replacementString, !documents[i].bookmarks.lines.isEmpty else { return true }
        let doc = documents[i], old = doc.bookmarks.positions
        doc.bookmarks.apply(old: textView.string, range: affectedCharRange, replacement: replacementString)
        if textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true { return true }
        if old != doc.bookmarks.positions { let updated = doc.bookmarks.positions; doc.bookmarks.positions = old; restoreBookmarks(updated, document: doc, editor: textView) }
        return true
    }
    @objc func indentLines(_ sender: Any?) { guard editors.indices.contains(current) else { return }; if indentMultipleSelections(remove: false) { return }; let editor = editors[current]; LineEditor.apply(LineOperations.indent(editor.string, selection: editor.selectedRange(), remove: false, spacesPerTab: resolvedIndentation(for: editor).width, useSpaces: resolvedIndentation(for: editor).useSpaces), to: editor) }
    @objc func unindentLines(_ sender: Any?) { guard editors.indices.contains(current) else { return }; if indentMultipleSelections(remove: true) { return }; let editor = editors[current]; LineEditor.apply(LineOperations.indent(editor.string, selection: editor.selectedRange(), remove: true, spacesPerTab: resolvedIndentation(for: editor).width, useSpaces: resolvedIndentation(for: editor).useSpaces), to: editor) }
    @objc func moveLinesUp(_ sender: Any?) { guard editors.indices.contains(current), allowSingleSelectionCommand(editors[current]) else { return }; let editor = editors[current]; LineEditor.apply(LineOperations.move(editor.string, selection: editor.selectedRange(), up: true), to: editor) }
    @objc func moveLinesDown(_ sender: Any?) { guard editors.indices.contains(current), allowSingleSelectionCommand(editors[current]) else { return }; let editor = editors[current]; LineEditor.apply(LineOperations.move(editor.string, selection: editor.selectedRange(), up: false), to: editor) }
    @objc func completeCurrentWord(_ sender: Any?) {
        guard editors.indices.contains(current), editors[current].isEditable, allowSingleSelectionCommand(editors[current]) else { return }
        editors[current].complete(sender)
    }
    @objc func sortLines(_ sender: NSMenuItem) {
        guard sender.tag >= 0, let mode = LineOrdering.SortMode(rawValue: sender.tag / 2) else { return }
        applyLineOrdering(.sort(mode, descending: sender.tag % 2 == 1))
    }
    @objc func performBlankOperation(_ sender: NSMenuItem) {
        guard let operation = BlankOperations.Operation(rawValue: sender.tag) else { return }
        applyBlankOperation(operation)
    }
    func applyBlankOperation(_ operation: BlankOperations.Operation) {
        guard editors.indices.contains(current), editors[current].isEditable, allowSingleSelectionCommand(editors[current]) else { return }
        let editor = editors[current], text = editor.string, selection = editor.selectedRange()
        let settings = resolvedIndentation(for: editor)
        blankGeneration += 1
        let generation = blankGeneration
        status.stringValue = "正在处理空白…"
        blankWorker.submit(after: 0) { [weak self, weak editor] in
            let edit = BlankOperations.edit(text, selection: selection, operation: operation, tabWidth: settings.width)
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, self.blankGeneration == generation else { return }
                guard let editor, self.editors.indices.contains(self.current), self.editors[self.current] === editor,
                      editor.isEditable, editor.string == text, editor.selectedRange() == selection, (editor as? SQLTextView)?.multipleSelections == nil,
                      self.resolvedIndentation(for: editor) == settings else { self.updateStatus(); return }
                LineEditor.apply(edit, to: editor)
                self.updateStatus()
            }
        }
    }
    @objc func reverseLineOrder(_ sender: Any?) { applyLineOrdering(.reverse) }
    @objc func randomizeLineOrder(_ sender: Any?) { applyLineOrdering(.randomize) }
    @objc func removeDuplicateLines(_ sender: Any?) { applyLineOrdering(.removeDuplicates) }
    @objc func removeConsecutiveDuplicateLines(_ sender: Any?) { applyLineOrdering(.removeConsecutiveDuplicates) }
    private enum OrderingResult {
        case lines(LineOperations.Edit?)
        case columns(LineOrdering.ColumnEdit?)
    }
    func applyLineOrdering(_ operation: LineOrdering.Operation) {
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView, editor.isEditable else { return }
        let selections = editor.multipleSelections
        if selections != nil {
            guard case .sort = operation, editor.canSortRectangle else {
                status.stringValue = "请先选择连续多行的矩形区域，或按 Esc 退出多选区"
                return
            }
        }
        let text = editor.string, selection = editor.selectedRange(), revision = editor.multiRevision?()
        let width = resolvedIndentation(for: editor).width
        let locale = Locale.current
        lineOrderingGeneration += 1
        let generation = lineOrderingGeneration
        status.stringValue = "正在处理行…"
        lineOrderingWorker.submit(after: 0) { [weak self, weak editor] in
            let result = Result { () throws -> OrderingResult in
                if let selections, case .sort(let mode, let descending) = operation {
                    return .columns(try LineOrdering.columnEdit(text, selections: selections, tabWidth: width,
                                                                mode: mode, descending: descending, locale: locale))
                }
                return .lines(try LineOrdering.edit(text, selection: selection, operation: operation, locale: locale))
            }
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, self.lineOrderingGeneration == generation else { return }
                guard let editor, self.editors.indices.contains(self.current), self.editors[self.current] === editor,
                      editor.isEditable, editor.multiRevision?() == revision, editor.string.utf16.elementsEqual(text.utf16),
                      editor.selectedRange() == selection, editor.multipleSelections == selections,
                      !editor.hasMarkedText(), self.resolvedIndentation(for: editor).width == width else { self.updateStatus(); return }
                switch result {
                case .success(.lines(let edit)): LineEditor.apply(edit, to: editor); self.updateStatus()
                case .success(.columns(let edit)):
                    if let edit, let selections {
                        let marks = self.documents[self.current].bookmarks.positions
                        let updates = marks.compactMapValues { edit.destinations[$0] }
                        _ = editor.applyMultiple(edit.plan, beforeSelections: selections, bookmarkUpdates: updates,
                                                 actionName: "按选定列排序")
                    }
                    self.updateStatus()
                case .failure(let error):
                    if let invalid = error as? LineOrdering.InvalidNumber { self.status.stringValue = "第 \(invalid.line) 行无法转换为小数，原文已保留" }
                    else { self.status.stringValue = "行操作失败，原文已保留" }
                }
            }
        }
    }
    func applyLineComment(_ action: CommentOperations.LineAction) {
        guard editors.indices.contains(current), editors[current].isEditable, allowSingleSelectionCommand(editors[current]) else { return }
        let editor = editors[current]
        LineEditor.apply(CommentOperations.lines(editor.string, selection: editor.selectedRange(), language: documents[current].language, action: action), to: editor)
    }
    @objc func toggleLineComment(_ sender: Any?) { applyLineComment(.toggle) }
    @objc func addLineComment(_ sender: Any?) { applyLineComment(.add) }
    @objc func removeLineComment(_ sender: Any?) { applyLineComment(.remove) }
    func applyBlockComment(remove: Bool) {
        guard editors.indices.contains(current), editors[current].isEditable, allowSingleSelectionCommand(editors[current]) else { return }
        let editor = editors[current], text = editor.string, selection = editor.selectedRange(), language = documents[current].language
        commentGeneration += 1
        let generation = commentGeneration
        guard remove else {
            LineEditor.apply(CommentOperations.block(text, selection: selection, language: language, remove: false), to: editor)
            return
        }
        commentWorker.submit(after: 0) { [weak self, weak editor] in
            let edit = CommentOperations.block(text, selection: selection, language: language, remove: true)
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, let editor, self.commentGeneration == generation,
                      self.editors.indices.contains(self.current), self.editors[self.current] === editor,
                      editor.isEditable, editor.string == text, editor.selectedRange() == selection, (editor as? SQLTextView)?.multipleSelections == nil,
                      self.documents[self.current].language == language else { return }
                LineEditor.apply(edit, to: editor)
            }
        }
    }
    @objc func addBlockComment(_ sender: Any?) { applyBlockComment(remove: false) }
    @objc func removeBlockComment(_ sender: Any?) { applyBlockComment(remove: true) }
    func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
        guard textView.isEditable, let documentIndex = editors.firstIndex(of: textView) else { return [] }
        let candidates = WordCompletion.candidates(in: textView.string, partialRange: charRange, language: documents[documentIndex].language)
        index?.pointee = candidates.isEmpty ? -1 : 0
        return candidates
    }
    @objc func goToMatchingBracket(_ sender: Any?) {
        guard editors.indices.contains(current) else { return }
        let editor = editors[current], text = editor.string, selection = editor.selectedRange()
        let language = documents[current].language
        let selectionSnapshot = editor.editingSelectionSnapshot
        bracketGeneration += 1
        let generation = bracketGeneration
        bracketWorker.submit(after: 0) { [weak self, weak editor] in
            let match = BracketMatching.match(in: text, at: selection.location, language: language)
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, let editor, self.bracketGeneration == generation,
                      self.editors.indices.contains(self.current), self.editors[self.current] === editor,
                      editor.string == text, editor.selectedRange() == selection, editor.editingSelectionSnapshot == selectionSnapshot,
                      self.documents[self.current].language == language else { return }
                guard let match else { self.status.stringValue = "没有匹配的括号"; return }
                editor.setSelectedRange(match)
                editor.scrollRangeToVisible(match)
                self.window.makeFirstResponder(editor)
            }
        }
    }
    @objc func goToLine(_ sender: Any?) {
        guard !editors.isEmpty else { return }
        let editor = editors[current], text = editor.string as NSString
        let count = LineEnding.convert(editor.string, to: .unix).components(separatedBy: "\n").count
        let alert = NSAlert(); alert.messageText = "跳转到行"; alert.informativeText = "输入行号（1–\(count)）"
        let field = NSTextField(string: "1"); field.frame = NSRect(x: 0, y: 0, width: 200, height: 24); alert.accessoryView = field
        alert.addButton(withTitle: "跳转"); alert.addButton(withTitle: "取消"); alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let requested = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)), requested >= 1, requested <= count else { NSSound.beep(); return }
        var offset = 0
        if requested > 1 { for _ in 1..<requested { offset = NSMaxRange(text.lineRange(for: NSRange(location: offset, length: 0))) } }
        editor.setSelectedRange(NSRange(location: min(offset, text.length), length: 0)); editor.scrollRangeToVisible(editor.selectedRange()); window.makeFirstResponder(editor)
    }
    @objc func saveAll(_ sender: Any?) {
        for i in documents.indices where documents[i].dirty {
            tabs.selectTabViewItem(at: i)
            if !save(i, forcePanel: false) { return }
        }
    }
    @objc func newDocument(_ sender: Any?) {
        let doc = Document(); documents.append(doc)
        doc.onBookmarkChange = { [weak self] in self?.scheduleRecovery() }
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.autoresizingMask = [.width, .height]
        let editor = SQLTextView(frame: scroll.bounds); editor.verticalEdges = verticalEdges; editor.isRichText = false; editor.isAutomaticQuoteSubstitutionEnabled = false; editor.isAutomaticDashSubstitutionEnabled = false; editor.isAutomaticTextReplacementEnabled = false
        editor.multiIndentation = { [weak self, weak editor] in guard let self, let editor else { return IndentationSettings() }; return self.resolvedIndentation(for: editor) }
        editor.onDropURLs = { [weak self] urls in self?.openDroppedURLs(urls) }
        editor.multiNewline = { [weak self, weak editor] position in guard let self, let editor else { return "\n" }; return AutoIndentation.insertion(in: editor.string as NSString, at: position, enabled: self.autoIndentEnabled) ?? "\n" }
        editor.onMultipleIndent = { [weak self, weak editor] remove in _ = self?.indentMultipleSelections(remove: remove, editor: editor) }
        editor.captureMultiBookmarks = { [weak doc] in doc?.bookmarks.positions ?? [:] }
        editor.restoreMultiBookmarks = { [weak doc, weak editor] positions in doc?.bookmarks.positions = positions; editor?.enclosingScrollView?.verticalRulerView?.needsDisplay = true }
        editor.remapMultiBookmarks = { [weak doc] old, changes, result in doc?.bookmarks.apply(old: old, changes: changes, result: result) }
        editor.onCompositionChanged = { [weak self, weak doc, weak editor] active in
            guard let self, let doc, let editor else { return }
            if active {
                doc.syntaxGeneration += 1
                doc.syntaxWorker.invalidate()
                doc.syntaxCancellation?.cancel()
                self.clearSQLHighlight(editor)
            } else {
                self.scheduleSyntax(editor: editor, document: doc)
                if doc.metrics == nil { self.scheduleMetrics(editor: editor, document: doc) }
                self.updateStatus()
            }
        }
        editor.onMultiSelectionChanged = { [weak self, weak editor, weak doc] in
            guard let self, let editor else { return }
            if editor.multipleSelections != nil { self.clearSQLHighlight(editor) }
            if doc?.dirty == true && self.recoverySessionLock != nil { self.scheduleRecovery() }
            self.updateStatus()
        }
        editor.onUnsupportedMultipleCommand = { [weak self] in self?.status.stringValue = "此命令暂不支持多选区，可按 Esc 保留首个选区后操作" }
        editor.onMultipleStatus = { [weak self] value in self?.status.stringValue = value }
        editor.multiMetrics = { [weak doc] in doc?.metrics }
        editor.multiRevision = { [weak doc] in doc?.metricsGeneration ?? 0 }
        editor.onDoubleClick = { [weak self, weak editor] in guard let self, let editor else { return }; self.highlightSQL(editor, allowValue: true) }
        editor.onIndent = { [weak self, weak editor] remove in guard let self, let editor else { return }; let settings = self.resolvedIndentation(for: editor); LineEditor.apply(LineOperations.indent(editor.string, selection: editor.selectedRange(), remove: remove, spacesPerTab: settings.width, useSpaces: settings.useSpaces), to: editor) }
        editor.onNewline = { [weak self, weak editor] in
            guard let self, let editor,
                  let value = AutoIndentation.insertion(in: editor.string as NSString, at: editor.selectedRange().location, enabled: self.autoIndentEnabled) else { return false }
            editor.insertText(value, replacementRange: editor.selectedRange())
            return true
        }
        editor.onPlainTab = { [weak self, weak editor] in guard let self, let editor, self.resolvedIndentation(for: editor).useSpaces else { return false }; let count = self.resolvedIndentation(for: editor).spacesToNextStop(in: editor.string as NSString, at: editor.selectedRange().location); editor.insertText(String(repeating: " ", count: count), replacementRange: editor.selectedRange()); return true }
        editor.textColor = .textColor; editor.backgroundColor = .textBackgroundColor; editor.insertionPointColor = .textColor
        editor.font = .monospacedSystemFont(ofSize: editorFontSize, weight: .regular); editor.isVerticallyResizable = true; editor.isHorizontallyResizable = true; editor.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude); editor.textContainer?.widthTracksTextView = false
        editor.maxSize = NSSize(width: 10_000_000, height: 10_000_000)
        editor.layoutManager?.delegate = editor.folding
        editor.textStorage?.delegate = editor.folding
        editor.folding.onCharactersChanged = { [weak editor, weak doc] range, delta in
            editor?.viewportSyntax = nil
            editor?.zoomAnchor = nil
            editor?.pendingViewport = nil
            (editor?.enclosingScrollView?.verticalRulerView as? LineRuler)?.charactersChanged(in: range, delta: delta)
            doc?.metrics = nil
            doc?.metricsGeneration += 1
        }
        editor.allowsUndo = true; editor.usesFindBar = true; editor.delegate = self; scroll.documentView = editor; editors.append(editor)
        applyIndentationStyle(to: editor)
        editor.layoutManager?.showsInvisibleCharacters = showsWhitespace
        let ruler = LineRuler(scrollView: scroll, editor: editor); ruler.document = doc; ruler.bookmarkMenu = { [weak self] in self?.makeBookmarkMenu() }; scroll.verticalRulerView = ruler; scroll.hasVerticalRuler = true; scroll.rulersVisible = true
        editor.onFoldChange = { [weak self, weak editor] in
            if let editor {
                self?.updateLayoutMode(editor)
                editor.viewportSyntax?.invalidate(editor)
                editor.viewportSyntax?.schedule(editor)
            }
        }
        editor.onViewportChange = { [weak self, weak doc] in
            if doc?.dirty == true && self?.recoverySessionLock != nil { self?.scheduleRecovery() }
        }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(editor, selector: #selector(SQLTextView.viewportChanged(_:)),
                                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(editor, selector: #selector(SQLTextView.userScrolled(_:)),
                                               name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        if wrapsLines { applyWrap(to: editor) }
        let item = NSTabViewItem(identifier: doc); item.label = doc.title; item.view = scroll; tabs.addTabViewItem(item); tabs.selectTabViewItem(item); window.makeFirstResponder(editor); updateStatus()
        refreshDocumentList()
    }
    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        openFiles(panel.urls)
    }
    @objc func openWithEncoding(_ sender: NSMenuItem) {
        guard TextFileCodec.Format.allCases.indices.contains(sender.tag) else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { openFiles(panel.urls, preferred: TextFileCodec.Format.allCases[sender.tag]) }
    }
    private func openBytes(_ data: Data, url: URL, canonical: URL, preferred: TextFileCodec.Format?) -> Bool {
        guard let file = try? PreparedFile(data: data, preferred: preferred) else { return false }
        installFile(file, url: url, canonical: canonical)
        return true
    }
    func installFile(_ file: PreparedFile, url: URL, canonical: URL) {
        newDocument(nil)
        let doc = documents[current], editor = editors[current]
        doc.url = url; doc.diskTargetURL = canonical; doc.format = file.format
        doc.encodingWarning = file.warning
        doc.text = file.text; doc.diskSnapshot = file.data; doc.language = SyntaxLanguage.detect(url)
        noteRecentFile(url); editor.string = file.text
        applyIndentationStyle(to: editor)
        scheduleSyntax(editor: editor, document: doc)
        scheduleMetrics(editor: editor, document: doc)
        refresh()
    }
    @objc func saveDocument(_ sender: Any?) {
        if !prepareLargeSave(current) { _ = save(current, forcePanel: false) }
    }
    @objc func saveAs(_ sender: Any?) { _ = save(current, forcePanel: true) }
    var confirmAmbiguousEncoding: ((String) -> Bool)?
    func confirmEncoding(_ warning: String, document: Document) -> Bool {
        if let confirmAmbiguousEncoding { return confirmAmbiguousEncoding(warning) }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "确认以 " + TextFileCodec.label(document.format) + " 覆盖“" + document.title + "”？"
        alert.informativeText = warning
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "确认保存")
        return alert.runModal() == .alertSecondButtonReturn
    }
    var confirmDiskOverwrite: ((FileChangeCheck.Result) -> Bool)?
    var reportSaveError: ((Error) -> Void)?
    var writeDocument = FileSaveSafety.write

    private func approveOverwrite(_ change: FileChangeCheck.Result) -> Bool {
        if let confirmDiskOverwrite { return confirmDiskOverwrite(change) }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = change == .missing ? "文件已被移动或删除" : "文件已被其他程序修改"
        alert.informativeText = "继续保存会写入当前编辑器内容。你可以取消并另存为新文件。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "仍然保存")
        return alert.runModal() == .alertSecondButtonReturn
    }

    func save(_ i: Int, forcePanel: Bool, copyTo: URL? = nil) -> Bool {
        guard documents.indices.contains(i) else { return false }
        let doc = documents[i], editor = editors[i], originalURL = doc.url
        guard doc.logMonitor == nil || copyTo != nil else { return false }
        if copyTo == nil && doc.pendingSave != nil { doc.cancelSavePreparation(); updateStatus() }
        let baseline = doc.diskSnapshot, originalTarget = doc.diskTargetURL, format = doc.format
        func committedText() -> String { (editor as? SQLTextView)?.committedString ?? editor.string }
        let committed = committedText()
        var target = copyTo ?? originalURL
        if copyTo == nil && (target == nil || forcePanel) {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = originalURL?.lastPathComponent ?? "未命名.txt"
            guard panel.runModal() == .OK else { return false }
            target = panel.url
        }
        guard let url = target else { return false }
        do {
            guard let data = TextFileCodec.encode(committed, format: format) else {
                throw NSError(domain: "NoteMac", code: 2, userInfo: [NSLocalizedDescriptionKey: "当前编码无法保存部分字符，请选择能保留全文的编码，例如 UTF-8。"])
            }
            let isOriginalPath = originalURL?.standardizedFileURL == url.standardizedFileURL
            let destination = try FileSaveSafety.destination(for: url, expected: isOriginalPath ? originalTarget : nil)
            func validateDocument() throws {
                guard documents.indices.contains(i), documents[i] === doc, editors[i] === editor,
                      doc.url == originalURL, doc.diskTargetURL == originalTarget, doc.diskSnapshot == baseline,
                      doc.format == format, (committedText() as NSString).isEqual(to: committed) else {
                    throw FileSaveSafety.SaveError.documentChanged
                }
                if documents.indices.contains(where: { $0 != i && documents[$0].diskTargetURL == destination }) {
                    throw NSError(domain: "NoteMac", code: 5, userInfo: [NSLocalizedDescriptionKey: "目标文件已在另一个标签中打开，请先关闭该标签或选择其他位置。"])
                }
            }
            try validateDocument()
            let version = try FileSaveSafety.version(at: destination)
            if copyTo != nil {
                try validateCopyTarget(destination, version: version)
                _ = try FileSaveSafety.destination(for: url, expected: destination)
                try writeDocument(data, destination, version)
                return true
            }
            if let baseline, destination == originalTarget {
                if let warning = doc.encodingWarning, data != baseline, !confirmEncoding(warning, document: doc) { return false }
                let observation = try FileChangeCheck.observe(url: destination, original: baseline)
                if observation.state != .unchanged {
                    guard approveOverwrite(observation.state) else { return false }
                    try validateDocument()
                    _ = try FileSaveSafety.destination(for: url, expected: destination)
                    guard try FileSaveSafety.version(at: destination) == version,
                          try FileChangeCheck.observe(url: destination, original: baseline).signature == observation.signature else {
                        throw FileSaveSafety.SaveError.versionChanged
                    }
                }
            }
            try validateDocument()
            _ = try FileSaveSafety.destination(for: url, expected: destination)
            try writeDocument(data, destination, version)
            if data != baseline || destination != originalTarget { doc.encodingWarning = nil }
            doc.lastNotifiedDiskChange = nil
            doc.url = url; doc.diskTargetURL = destination; doc.diskSnapshot = data; doc.dirty = false
            noteRecentFile(url); refresh(); scheduleRecovery()
            return true
        } catch {
            if let reportSaveError { reportSaveError(error) } else { NSAlert(error: error).runModal() }
            return false
        }
    }
    func confirm(_ i: Int) -> Bool {
        guard documents[i].dirty else { return true }
        let a = NSAlert(); a.messageText = "保存对“\(documents[i].title)”的更改？"; a.addButton(withTitle: "保存"); a.addButton(withTitle: "取消"); a.addButton(withTitle: "不保存")
        switch a.runModal() { case .alertFirstButtonReturn: return save(i, forcePanel: false); case .alertThirdButtonReturn: return true; default: return false }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        updateFileMonitoring()
        checkOpenFilesForChanges()
    }
    func windowDidBecomeKey(_ notification: Notification) { checkOpenFilesForChanges() }
    func updateFileMonitoring() {
        guard fileMonitoringEnabled else { return }
        fileWatcher.setFiles(documents.compactMap(\.url))
    }
    @objc func reloadDocument(_ sender: Any?) {
        guard documents.indices.contains(current), documents[current].url != nil else { return }
        let index = current
        guard confirm(index) else { return }
        do {
            try reloadFromDisk(index)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
    func reloadFromDisk(_ index: Int) throws {
        guard documents.indices.contains(index), documents[index].logMonitor == nil, let url = documents[index].url else { return }
        let document = documents[index]
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        let data = try Data(contentsOf: target)
        guard let text = TextFileCodec.decode(data, as: document.format) else {
            throw NSError(domain: "NoteMac", code: 6, userInfo: [NSLocalizedDescriptionKey: "无法使用当前编码读取磁盘文件，请使用编码菜单选择其他编码。"])
        }
        applyReload(index, target: target, data: data, text: text)
    }
    func applyReload(_ index: Int, target: URL, data: Data, text: String) {
        let document = documents[index]
        document.cancelSavePreparation()
        let editor = editors[index]
        let ns = text as NSString
        let cursor = min(editor.selectedRange().location, ns.length)
        let safeCursor = cursor < ns.length ? ns.rangeOfComposedCharacterSequence(at: cursor).location : cursor
        editor.string = text
        editor.setSelectedRange(NSRange(location: safeCursor, length: 0))
        editor.undoManager?.removeAllActions()
        document.text = text
        document.diskSnapshot = data
        document.encodingWarning = TextFileCodec.warning(for: data, format: document.format)
        document.lastNotifiedDiskChange = nil
        document.diskTargetURL = target
        document.bookmarks.positions.removeAll()
        document.dirty = false
        applyIndentationStyle(to: editor)
        if index == current { clearSQLHighlight(editor) }
        scheduleSyntax(editor: editor, document: document)
        scheduleMetrics(editor: editor, document: document)
        refresh()
        scheduleRecovery()
    }
    @objc func printDocument(_ sender: Any?) {
        guard editors.indices.contains(current) else { return }
        let editor = editors[current]
        let font = editor.font ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
        let operation = DocumentPrinting.operation(text: editor.string, font: font, printInfo: .shared)
        operation.jobTitle = documents[current].url?.lastPathComponent ?? "未命名"
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
    @objc func nextTab(_ sender: Any?) { selectAdjacentTab(offset: 1) }
    @objc func previousTab(_ sender: Any?) { selectAdjacentTab(offset: -1) }
    @objc func moveTabLeft(_ sender: Any?) { moveCurrentTab(offset: -1) }
    @objc func moveTabRight(_ sender: Any?) { moveCurrentTab(offset: 1) }
    func moveCurrentTab(offset: Int) {
        guard offset == -1 || offset == 1 else { return }
        moveDocumentTab(from: current, to: current + offset)
    }
    func moveDocumentTab(from source: Int, to destination: Int) {
        guard source != destination, documents.indices.contains(source), documents.indices.contains(destination) else { return }
        let item = tabs.tabViewItem(at: source)
        let tabDelegate = tabs.delegate
        tabs.delegate = nil
        tabs.removeTabViewItem(item)
        let document = documents.remove(at: source)
        let editor = editors.remove(at: source)
        documents.insert(document, at: destination)
        editors.insert(editor, at: destination)
        tabs.insertTabViewItem(item, at: destination)
        tabs.delegate = tabDelegate
        tabs.selectTabViewItem(item)
        window.makeFirstResponder(editors[destination])
        refresh()
        scheduleRecovery()
    }
    func selectAdjacentTab(offset: Int) {
        guard !documents.isEmpty else { return }
        let index = (current + offset + documents.count) % documents.count
        tabs.selectTabViewItem(at: index)
        window.makeFirstResponder(editors[index])
    }
    @objc func closeTab(_ sender: Any?) {
        closeDocuments([current], confirming: confirm)
    }
    @objc func closeOtherTabs(_ sender: Any?) {
        closeDocuments(documents.indices.filter { $0 != current }, confirming: confirm)
    }
    @objc func closeAllTabs(_ sender: Any?) {
        closeDocuments(Array(documents.indices), confirming: confirm)
    }
    func closeDocuments(_ indices: [Int], confirming confirmClose: (Int) -> Bool) {
        let targets = Set(indices).filter { documents.indices.contains($0) }.sorted()
        for index in targets {
            if documents[index].dirty {
                tabs.selectTabViewItem(at: index)
                window.makeFirstResponder(editors[index])
            }
            guard confirmClose(index) else { return }
        }
        for index in targets.reversed() {
            documents[index].cancelSavePreparation()
            editors[index].undoManager?.removeAllActions()
            tabs.removeTabViewItem(tabs.tabViewItem(at: index))
            documents.remove(at: index)
            editors.remove(at: index)
        }
        if documents.isEmpty { newDocument(nil) }
        if editors.indices.contains(current) { window.makeFirstResponder(editors[current]) }
        refresh()
        scheduleRecovery()
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let keep = keepsDrafts && sessionStore != nil
        if !keep { for i in documents.indices where !confirm(i) { return .terminateCancel } }
        if sessionStore != nil && !saveSession(includingDrafts: keep) { return .terminateCancel }
        if fileMonitoringEnabled { fileWatcher.stop() }
        recoveryTimer?.invalidate()
        if recoveryDiscoveryEnabled { persistRecovery(documents: [], synchronous: true) }
        return .terminateNow
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { NSApp.terminate(nil); return false }
    func textDidChange(_ notification: Notification) {
        guard let editor = notification.object as? NSTextView,
              (editor as? SQLTextView)?.updatingPreview != true,
              let i = editors.firstIndex(of: editor) else { return }
        let doc = documents[i], wasDirty = doc.dirty
        if doc.logMonitor != nil { stopLogMonitor(i) }
        doc.dirty = true
        clearSQLHighlight(editor)
        scheduleSyntax(editor: editor, document: doc)
        scheduleMetrics(editor: editor, document: doc)
        editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        // Subsequent keystrokes don't change the tab title or the list.
        if wasDirty { updateStatus() } else { refresh() }
        scheduleRecovery()
    }
    func scheduleMetrics(editor: NSTextView, document: Document) {
        document.metricsGeneration += 1; document.metrics = nil
        let generation = document.metricsGeneration, snapshot = editor.string
        document.metricsWorker.submit(after: 0.08) { [weak self, weak editor, weak document] in
            let index = TextMetrics(snapshot)
            DispatchQueue.main.async { [weak self, weak editor, weak document] in
                guard let self, let editor, let document, document.metricsGeneration == generation else { return }
                document.metrics = index
                self.updateRuler(editor: editor, document: document)
                (editor as? SQLTextView)?.restoreAfterRulerUpdate()
                if self.editors.indices.contains(self.current), self.editors[self.current] === editor { self.updateStatus() }
            }
        }
    }
    func scheduleRecovery() {
        guard recoveryTimer == nil else { return }
        recoveryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.recoveryTimer = nil; self?.saveRecovery() }
    }
    private func recoveryDocument(at i: Int) -> RecoveryDocument {
        RecoveryDocument(originalPath: documents[i].url?.path, text: (editors[i] as? SQLTextView)?.committedString ?? editors[i].string, originalTargetPath: documents[i].diskTargetURL?.path, originalBytes: documents[i].diskSnapshot, format: documents[i].format.rawValue, language: documents[i].language.rawValue, cursor: ((editors[i] as? SQLTextView)?.committedSelection ?? editors[i].selectedRange()).location)
    }
    func saveRecovery() {
        let indices = documents.indices.filter { documents[$0].dirty }
        let items = indices.map { i in
            var item = recoveryDocument(at: i)
            item.bookmarks = documents[i].bookmarks.lines.sorted()
            item.readOnly = !editors[i].isEditable
            item.selectionLength = ((editors[i] as? SQLTextView)?.committedSelection ?? editors[i].selectedRange()).length
            item.selections = (editors[i] as? SQLTextView)?.savedSelections
            item.scrollY = Double(editors[i].enclosingScrollView?.contentView.bounds.minY ?? 0)
            item.viewport = (editors[i] as? SQLTextView)?.captureViewport()
            return item
        }
        persistRecovery(documents: items, synchronous: false, selectedIndex: indices.firstIndex(of: current))
    }
    func persistRecovery(documents items: [RecoveryDocument], synchronous: Bool, selectedIndex: Int? = nil) {
        guard let url = recoveryURL else { return }
        let snapshot = RecoverySnapshot(version: 1, savedAt: Date(), documents: items, selectedIndex: selectedIndex)
        let write = { [weak self] in
            do { try RecoveryStore.save(snapshot, to: url) }
            catch { DispatchQueue.main.async { [weak self] in guard let self, !self.recoveryErrorReported else { return }; self.recoveryErrorReported = true; let alert = NSAlert(error: error); alert.informativeText = "未保存内容的恢复备份写入失败，请尽快手动保存文件。\n\(error.localizedDescription)"; alert.runModal() } }
        }
        if synchronous { recoveryQueue.sync(execute: write) } else { recoveryQueue.async(execute: write) }
    }
    @objc func restoreBackup(_ sender: Any?) {
        let panel = NSOpenPanel(); panel.message = "选择要恢复的备份。"; panel.allowedContentTypes = [.json]
        panel.directoryURL = recoveryURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let snapshot = try RecoveryStore.load(from: url)
            guard !snapshot.documents.isEmpty else { let alert = NSAlert(); alert.messageText = "此备份没有未保存的文档"; alert.runModal(); return }
            var associate = false
            if snapshot.documents.contains(where: { $0.originalPath != nil && $0.originalBytes != nil && $0.originalTargetPath != nil }) {
                let alert = NSAlert(); alert.messageText = "如何恢复备份？"
                alert.informativeText = "默认恢复为未命名副本。也可尝试关联原文件；文件已更改时，保存前会提示。无法安全关联的文档仍作为未命名副本打开。"
                alert.addButton(withTitle: "恢复为未命名"); alert.addButton(withTitle: "尝试关联原文件"); alert.addButton(withTitle: "取消")
                switch alert.runModal() { case .alertFirstButtonReturn: break; case .alertSecondButtonReturn: associate = true; default: return }
            }
            let unassociated = restoreSnapshot(snapshot, associateOriginals: associate)
            if associate && unassociated > 0 { let alert = NSAlert(); alert.messageText = "部分备份已作为未命名副本恢复"; alert.informativeText = "\(unassociated) 个文档的原文件不可用、目标已改变、信息不完整或已在其他标签打开。"; alert.runModal() }
        } catch { NSAlert(error: error).runModal() }
    }
    @discardableResult func restoreSnapshot(_ snapshot: RecoverySnapshot, associateOriginals: Bool) -> Int {
        let offset = documents.count
        let skipped = restoreDocuments(snapshot.documents, associateOriginals: associateOriginals)
        if let index = snapshot.selectedIndex, snapshot.documents.indices.contains(index) {
            tabs.selectTabViewItem(at: offset + index)
            window.makeFirstResponder(editors[offset + index])
        }
        return skipped
    }
    @discardableResult func restoreDocuments(_ savedDocuments: [RecoveryDocument], associateOriginals: Bool) -> Int {
        var unassociated = 0
        for saved in savedDocuments {
            let target = associateOriginals ? RecoveryBinding.target(for: saved, openTargets: documents.compactMap(\.diskTargetURL)) : nil
            if associateOriginals && saved.originalPath != nil && target == nil { unassociated += 1 }
            newDocument(nil); let i = current, doc = documents[i], editor = editors[i]
            editor.string = saved.text; doc.dirty = true
            if let name = saved.format, let format = TextFileCodec.Format(rawValue: name) { doc.format = format }
            if let name = saved.language, let language = SyntaxLanguage(rawValue: name) { doc.language = language }
            if let target { doc.url = target.url; doc.diskTargetURL = target.canonical; doc.diskSnapshot = target.baseline; doc.format = target.format; doc.encodingWarning = TextFileCodec.warning(for: target.baseline, format: target.format) }
            editor.undoManager?.removeAllActions()
            applyIndentationStyle(to: editor)
            var state = SavedSession.Item(path: saved.originalPath ?? "", cursor: saved.cursor ?? 0,
                                          language: doc.language.rawValue, bookmarks: saved.bookmarks)
            state.selectionLength = saved.selectionLength
            state.selections = saved.selections
            state.readOnly = saved.readOnly
            state.scrollY = saved.scrollY
            state.viewport = saved.viewport
            scheduleSyntax(editor: editor, document: doc); scheduleMetrics(editor: editor, document: doc)
            restoreEditorState(state, at: i, matchingText: true)
        }
        refresh(); scheduleRecovery(); return unassociated
    }
    func textViewDidChangeSelection(_ notification: Notification) {
        if let editor = notification.object as? SQLTextView, editor.updatingPreview || editor.composition != nil { return }
        if documents.indices.contains(current), documents[current].dirty, recoverySessionLock != nil { scheduleRecovery() }
        if let editor = notification.object as? NSTextView { if (editor as? SQLTextView)?.multipleSelections != nil { clearSQLHighlight(editor) } else { highlightSQL(editor, allowValue: false) } }; updateStatus() }
    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        if documentListItem?.isCollapsed == false, documents.indices.contains(current) {
            documentList?.select(documents[current].id)
        }
        if recoverySessionLock != nil && documents.contains(where: { $0.dirty }) { scheduleRecovery() }
        if editors.indices.contains(current) { (editors[current] as? SQLTextView)?.scheduleZoomCorrection() }
        for editor in editors { clearSQLHighlight(editor) }; updateStatus(); checkCurrentFileForChanges() }
    func refresh() { for i in documents.indices { tabs.tabViewItem(at: i).label = documents[i].title }; updateStatus(); updateFileMonitoring(); refreshDocumentList() }
    func updateStatus() {
        guard documents.indices.contains(current), editors.indices.contains(current) else { return }
        let editor = editors[current], document = documents[current], text = editor.string as NSString, selected = editor.selectedRange()
        let selections = (editor as? SQLTextView)?.multipleSelections
        let selectionMode = selections.map { "    多选区：\($0.count)" } ?? ""
        let encodingLabel = TextFileCodec.label(document.format) + (document.encodingWarning == nil ? "" : " ⚠ 核对编码")
        status.toolTip = document.encodingWarning
        let overwriting = (editor as? SQLTextView)?.overwriteMode == true
        typingModeButton.title = editor.isEditable ? (overwriting ? "OVR" : "INS") : "只读"
        typingModeButton.isEnabled = editor.isEditable && !editor.hasMarkedText()
        typingModeButton.toolTip = editor.isEditable ? (overwriting ? "覆盖输入，点击切换到插入模式" : "插入模式，点击切换到覆盖输入") : "当前标签只读"
        let opening = (document.pendingSave == nil ? "" : " 正在准备保存  |") + (document.logMonitor?.label ?? "") + (fileOpening.active.map { " 正在打开 " + $0.url.lastPathComponent + "  |" } ?? "")
        guard let metrics = document.metrics, metrics.length == text.length else {
            status.stringValue = opening + "  \(document.language.rawValue)       |       长度：\(text.length)    行列统计中…       |       \(encodingLabel)\(selectionMode)"
            return
        }
        let pos = metrics.position(in: text, offset: selected.location)
        status.stringValue = opening + "  \(document.language.rawValue)       |       长度：\(text.length)    行数：\(metrics.starts.count)       |       行：\(pos.line)    列：\(pos.column)    选中：\(selected.length)       |       \(metrics.lineEnding)       |       \(encodingLabel)\(selectionMode)"
    }
}

extension NSMenuItem {
    static func withFindTag() -> NSMenuItem { let item = NSMenuItem(); item.tag = Int(NSFindPanelAction.showFindPanel.rawValue); return item }
}

