import AppKit

struct FoldBlock {
    let line: Int
    let last: Int
    let level: Int
    let start: Int
    let hidden: Range<Int>

    static func parse(_ text: String, language: SyntaxLanguage, tokens: [SyntaxHighlighter.Token], cancellation: SearchCancellation? = nil) -> [FoldBlock] {
        guard language != .plain, cancellation?.isCancelled != true else { return [] }
        let metrics = TextMetrics(text), starts = metrics.starts
        var units = Array(text.utf16)
        var ends = [Int: Int]()
        var literalContinuations = IndexSet()
        var routineEdges = Set<Int>()
        func record(_ start: Int, _ end: Int) {
            if end > start { ends[start] = max(ends[start] ?? start, end) }
        }
        for (index, token) in tokens.enumerated() {
            if index % 1024 == 0 && cancellation?.isCancelled == true { return [] }
            guard token.kind == .comment || token.kind == .string else { continue }
            let a = token.range.location, b = NSMaxRange(token.range)
            let first = metrics.lineNumber(at: token.literalStart ?? a) - 1
            let last = metrics.lineNumber(at: b - 1) - 1
            record(first, last)
            if language == .sql && token.literalStart != nil {
                routineEdges.insert(a)
                for i in a..<b { units[i] = 32 }
                units[a] = 36
                continue
            }
            if language == .python && token.kind == .string {
                // A fragment ending with a newline can leave an unmasked
                // interpolation brace at column zero on the following line.
                let start = metrics.lineNumber(at: a) - 1
                let end = metrics.lineNumber(at: b) - 1
                if end > start { literalContinuations.insert(integersIn: (start + 1)...end) }
            }
            for i in a..<b where units[i] != 10 && units[i] != 13 { units[i] = token.kind == .comment ? 32 : 95 }
        }
        var stack: [(UInt16, Int)] = []
        // SQLLexer marks standalone GO commands, including repeat counts.
        let batches = language == .sql ? Set(tokens.compactMap { token -> Int? in
            guard token.kind == .keyword, token.range.length == 2 else { return nil }
            let i = token.range.location
            return (units[i] | 32) == 103 && (units[i+1] | 32) == 111 ? i : nil
        }) : []
        var sqlBlocks: [(kind: String, line: Int)] = []
        // IF and WHILE also occur without a matching END (e.g. T-SQL).
        // Wait for a body delimiter at the same depth as the condition.
        var condition: (kind: String, line: Int, depth: Int)?
        var suffix = -1
        func nextWord(_ offset: Int) -> (start: Int, word: String) {
            var i = offset
            while i < units.count && SQLLexer.isWhitespace(units[i]) { i += 1 }
            let start = i
            while i < units.count && isWord(units[i]) { i += 1 }
            return (start, String(decoding: units[start..<i], as: UTF16.self).uppercased())
        }
        var indentation: [(Int, Int)] = []
        var previous = -1
        for (line, start) in starts.enumerated() {
            if line % 256 == 0 && cancellation?.isCancelled == true { return [] }
            var end = line + 1 < starts.count ? starts[line + 1] : units.count
            while end > start && [9,10,13,32].contains(units[end - 1]) { end -= 1 }
            guard end > start else { continue }
            if language == .python && stack.isEmpty && !literalContinuations.contains(line) {
                var indent = 0
                for c in units[start..<end] {
                    if c == 32 { indent += 1 } else if c == 9 { indent += 8 - indent % 8 } else { break }
                }
                while let top = indentation.last, top.0 >= indent {
                    record(top.1, previous)
                    indentation.removeLast()
                }
                if units[end - 1] == 58 { indentation.append((indent, line)) }
            }
            previous = line
            var i = start
            while i < end {
                if i % 4096 == 0 && cancellation?.isCancelled == true { return [] }
                let c = units[i]
                switch c {
                case 36 where routineEdges.contains(i):
                    sqlBlocks.removeAll()
                    condition = nil
                    stack.removeAll()
                case 59 where language == .sql: condition = nil
                case 123: stack.append((125, line))
                case 91: stack.append((93, line))
                case 40: stack.append((41, line))
                case 125,93,41:
                    if let top = stack.last, top.0 == c { record(top.1, line); stack.removeLast() }
                default:
                    if language == .sql && isWord(c) {
                        let a = i
                        while i < end && isWord(units[i]) { i += 1 }
                        if batches.contains(a) {
                            condition = nil
                            sqlBlocks.removeAll()
                            stack.removeAll()
                            continue
                        }
                        guard a != suffix, a == 0 || ![35,36,64].contains(units[a-1]) else { continue }
                        let word = String(decoding: units[a..<i], as: UTF16.self).uppercased()
                        switch word {
                        case "IF", "WHILE", "FOR", "FOREACH":
                            if stack.isEmpty && condition == nil {
                                condition = (word, line, sqlBlocks.count)
                            }
                        case "THEN", "DO", "LOOP":
                            if let header = condition, stack.isEmpty, header.depth == sqlBlocks.count,
                               header.kind == "IF" ? word == "THEN" : word == "LOOP" || (word == "DO" && header.kind != "FOREACH") {
                                sqlBlocks.append((word == "LOOP" ? "LOOP" : header.kind, header.line))
                                condition = nil
                            } else if word == "LOOP" {
                                sqlBlocks.append((word, line))
                            }
                        case "REPEAT":
                            let next = nextWord(i).start
                            // REPEAT(text, count) is a scalar function.
                            if stack.isEmpty && next < units.count && units[next] != 40 {
                                sqlBlocks.append((word, line))
                            }
                        case "BEGIN":
                            condition = nil
                            let next = nextWord(i)
                            if ["TRAN", "TRANSACTION", "DISTRIBUTED", "WORK", "DEFERRED", "IMMEDIATE", "EXCLUSIVE", "DIALOG", "CONVERSATION"].contains(next.word) { continue }
                            if next.start < units.count && units[next.start] == 59 { continue } // BEGIN;
                            sqlBlocks.append((["TRY", "CATCH"].contains(next.word) ? next.word : word, line))
                        case "CASE":
                            sqlBlocks.append((word, line))
                        case "END":
                            // Consume qualified endings even across comments and newlines.
                            // END IF must never close an enclosing BEGIN.
                            let next = nextWord(i)
                            let qualified = ["CASE", "IF", "LOOP", "WHILE", "REPEAT", "TRY", "CATCH"].contains(next.word)
                                || (next.word == "FOR" && sqlBlocks.last?.kind == "FOR")
                            if qualified { suffix = next.start }
                            guard let top = sqlBlocks.last,
                                  qualified ? top.kind == next.word : ["BEGIN", "CASE"].contains(top.kind)
                            else { continue }
                            record(top.line, qualified ? metrics.lineNumber(at: next.start) - 1 : line)
                            sqlBlocks.removeLast()
                            if let header = condition, header.depth > sqlBlocks.count { condition = nil }
                        default: break
                        }
                        continue
                    }
                }
                i += 1
            }
        }
        for item in indentation { record(item.1, previous) }
        var parents = [Int](), result = [FoldBlock]()
        guard cancellation?.isCancelled != true else { return [] }
        for line in ends.keys.sorted() {
            let last = ends[line]!
            while let parent = parents.last, parent <= line { parents.removeLast() }
            if let parent = parents.last, last > parent { continue }
            var a = starts[line + 1], b = last + 1 < starts.count ? starts[last + 1] : units.count
            func trimEnd(_ index: inout Int, _ minimum: Int) {
                if index > minimum && units[index - 1] == 10 { index -= 1 }
                if index > minimum && units[index - 1] == 13 { index -= 1 }
            }
            trimEnd(&a, starts[line])
            trimEnd(&b, starts[last])
            result.append(FoldBlock(line: line, last: last, level: parents.count + 1, start: starts[line], hidden: a..<b))
            parents.append(last)
        }
        return result
    }
    private static func isWord(_ c: UInt16) -> Bool {
        (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) || c == 95
    }
}

struct FoldReplacementMap {
    let spans: [BufferReplacement.Span]
    let reverse: Bool

    func shift(for block: FoldBlock) -> Int? {
        var low = 0, high = spans.count
        while low < high {
            let mid = low + (high - low) / 2
            let start = reverse ? spans[mid].replacement : spans[mid].original
            if start <= block.start { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        let span = spans[low - 1]
        let start = reverse ? span.replacement : span.original
        guard block.hidden.upperBound <= start + span.length else { return nil }
        return (reverse ? span.original : span.replacement) - start
    }
}

extension SQLTextView {
    // Put the mapping on both sides of TextKit's text undo. The first
    // callback supplies offsets and the last restores the user's selection.
    fileprivate func registerFoldMapping(_ spans: [BufferReplacement.Span], restore: NSRange?) {
        undoManager?.registerUndo(withTarget: self) { view in
            if let restore {
                view.folding.replayingReplacement = false
                view.folding.replacementMap = nil
                // TextKit selects the entire replaced buffer on undo. Restore
                // the user's selection instead of revealing every folded line.
                if NSMaxRange(restore) <= (view.textStorage?.length ?? 0) {
                    view.setSelectedRange(restore)
                }
                view.registerFoldMapping(spans, restore: nil)
            } else {
                view.registerFoldMapping(spans, restore: view.selectedRange())
                view.folding.replayingReplacement = true
                view.folding.replacementMap = FoldReplacementMap(spans: spans, reverse: view.undoManager?.isUndoing == true)
            }
        }
    }
}

extension NSTextView {
    var hasCollapsedBlocks: Bool { (self as? SQLTextView)?.folding.collapsed.isEmpty == false }

    func applyBufferReplacement(_ edit: BufferReplacement.Edit) -> Bool {
        guard isEditable, let storage = textStorage else { return false }
        let view = self as? SQLTextView
        var trackUndo = false
        if let view, hasCollapsedBlocks, !edit.unchanged.isEmpty {
            breakUndoCoalescing()
            // TextKit records undo inside shouldChangeText. Register the
            // first callback only once the app delegate accepts the change.
            view.folding.onAcceptReplacement = {
                trackUndo = true
                view.registerFoldMapping(edit.unchanged, restore: view.selectedRange())
            }
            if delegate == nil { view.folding.acceptReplacement() }
        }
        let range = NSRange(location: 0, length: storage.length)
        let accepted = shouldChangeText(in: range, replacementString: edit.replacement)
        view?.folding.onAcceptReplacement = nil
        guard accepted else { return false }
        if hasCollapsedBlocks && !edit.unchanged.isEmpty {
            view?.folding.replacementMap = FoldReplacementMap(spans: edit.unchanged, reverse: false)
        }
        storage.replaceCharacters(in: range, with: edit.replacement)
        didChangeText()
        if trackUndo {
            view?.registerFoldMapping(edit.unchanged, restore: nil)
            breakUndoCoalescing()
        }
        return true
    }
}

final class FoldLayout: NSObject, NSLayoutManagerDelegate, NSTextStorageDelegate {
    var language: SyntaxLanguage = .plain
    var needsRelayout = false
    var onAcceptReplacement: (() -> Void)?
    func acceptReplacement() {
        let callback = onAcceptReplacement
        onAcceptReplacement = nil
        callback?()
    }
    var replacementMap: FoldReplacementMap?
    var replayingReplacement = false
    var onCharactersChanged: ((NSRange, Int) -> Void)?

    // AppKit reports the new range, including edits from undo and redo. Remap
    // before the layout manager generates glyphs for the changed storage.
    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range edited: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        let mapping = replacementMap
        replacementMap = nil
        onCharactersChanged?(edited, delta)
        guard !blocks.isEmpty else { return }
        guard !collapsed.isEmpty else { blocks.removeAll(); return }
        let oldEnd = NSMaxRange(edited) - delta
        var mapped = [Int: FoldBlock]()
        var retained = Set<Int>()
        var metrics: TextMetrics?
        let updated = mapping == nil ? nil : storage.string as NSString
        for block in blocks.values {
            let next: FoldBlock
            if mapping == nil && edited.location > block.hidden.upperBound {
                next = block
            } else {
                let shift: Int
                if let mapping {
                    guard let offset = mapping.shift(for: block) else { continue }
                    shift = offset
                } else {
                    guard oldEnd <= block.start else { continue }
                    shift = delta
                }
                let start = block.start + shift
                guard start >= 0 && start < storage.length else { continue }
                if metrics == nil { metrics = TextMetrics(storage.string) }
                guard let metrics else { continue }
                let line = metrics.lineNumber(at: start) - 1
                guard metrics.starts[line] == start else { continue }
                let hidden = (block.hidden.lowerBound + shift)..<(block.hidden.upperBound + shift)
                if let updated, hidden.upperBound < updated.length {
                    let unit = updated.character(at: hidden.upperBound)
                    guard unit == 10 || unit == 13 else { continue }
                }
                next = FoldBlock(line: line, last: line + (block.last - block.line),
                                 level: block.level, start: start, hidden: hidden)
            }
            mapped[next.line] = next
            if collapsed.contains(block.line) { retained.insert(next.line) }
        }
        needsRelayout = needsRelayout || retained.count != collapsed.count
        blocks = mapped
        updateHidden(retained)
    }

    func updateHidden(_ headers: Set<Int>) {
        collapsed = headers
        hidden = IndexSet()
        lines = IndexSet()
        for line in headers.sorted() {
            guard let block = blocks[line], !lines.contains(line) else { continue }
            hidden.insert(integersIn: block.hidden)
            lines.insert(integersIn: (line + 1)...block.last)
        }
    }

    var blocks = [Int: FoldBlock]()
    var collapsed = Set<Int>()
    var hidden = IndexSet()
    var lines = IndexSet()
    func layoutManager(_ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes indexes: UnsafePointer<Int>,
                       font: NSFont, forGlyphRange range: NSRange) -> Int {
        guard !hidden.isEmpty else { return 0 }
        var flags = Array(UnsafeBufferPointer(start: props, count: range.length))
        for i in flags.indices where hidden.contains(indexes[i]) { flags[i] = .null }
        manager.setGlyphs(glyphs, properties: flags, characterIndexes: indexes, font: font, forGlyphRange: range)
        return range.length
    }
}

extension SQLTextView {
    func installFolds(_ blocks: [FoldBlock]) {
        let fresh = Dictionary(uniqueKeysWithValues: blocks.map { ($0.line, $0) })
        let retained = folding.collapsed.filter { line in
            guard let old = folding.blocks[line], let new = fresh[line] else { return false }
            return old.start == new.start && old.hidden == new.hidden
        }
        folding.blocks = fresh
        if retained != folding.collapsed || folding.needsRelayout { setFolds(retained) }
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    func setFolds(_ lines: Set<Int>) {
        guard let manager = layoutManager, let storage = textStorage else { return }
        folding.needsRelayout = false
        folding.updateHidden(lines)
        onFoldChange?()
        onViewportChange?()
        for line in lines where !folding.lines.contains(line) {
            guard let block = folding.blocks[line] else { continue }
            if block.hidden.contains(selectedRange().location) || NSIntersectionRange(selectedRange(), NSRange(block.hidden)).length > 0 {
                setSelectedRange(NSRange(location: block.start, length: 0))
                break
            }
        }
        let all = NSRange(location: 0, length: storage.length)
        manager.invalidateGlyphs(forCharacterRange: all, changeInLength: 0, actualCharacterRange: nil)
        manager.invalidateLayout(forCharacterRange: all, actualCharacterRange: nil)
        // Resolve long hidden runs before TextKit requests layout in smaller
        // chunks. Otherwise the typesetter can see a partial null-glyph run.
        for range in folding.hidden.rangeView where range.count > 8192 {
            manager.ensureGlyphs(forCharacterRange: NSRange(range))
        }
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
        viewportSyntax?.invalidate(self)
        if let viewportSyntax { viewportSyntax.schedule(self) }
    }

    func revealFold(_ range: NSRange) {
        guard !folding.replayingReplacement, !folding.hidden.isEmpty, range.location != NSNotFound else { return }
        let remaining = folding.collapsed.filter { line in
            guard let block = folding.blocks[line] else { return false }
            return !block.hidden.contains(range.location) && NSIntersectionRange(range, NSRange(block.hidden)).length == 0
        }
        if remaining != folding.collapsed { setFolds(remaining) }
    }
}

extension App {
    func addFoldCommands(_ menu: NSMenu) {
        menu.addItem(.separator())
        for sign in [1, -1] {
            let verb = sign == 1 ? "折叠" : "展开"
            let key = sign == 1 ? "[" : "]"
            for (tag, name) in [(9, verb + "当前代码块"), (10, "全部" + verb)] {
                let item = menu.addItem(withTitle: name, action: #selector(changeFold(_:)), keyEquivalent: key)
                item.tag = sign * tag
                item.keyEquivalentModifierMask = tag == 9 ? [.command, .option] : [.command, .option, .shift]
            }
            let sub = NSMenu(title: verb + "层级")
            menu.addItem(withTitle: sub.title, action: nil, keyEquivalent: "").submenu = sub
            for level in 1...8 {
                let item = sub.addItem(withTitle: verb + "第 \(level) 层", action: #selector(changeFold(_:)), keyEquivalent: String(level))
                item.tag = sign * level
                item.keyEquivalentModifierMask = sign == 1 ? [.command, .option] : [.command, .option, .shift]
            }
        }
    }

    @objc func changeFold(_ item: NSMenuItem) {
        guard editors.indices.contains(current), let view = editors[current] as? SQLTextView,
              !view.hasMarkedText(), view.multipleSelections == nil else { return }
        let state = view.folding, tag = abs(item.tag)
        let targets: Set<Int>
        if tag == 9 {
            let position = view.selectedRange().location
            guard let block = state.blocks.values.filter({ $0.start <= position && position <= $0.hidden.upperBound &&
                (item.tag > 0 || state.collapsed.contains($0.line)) }).max(by: { $0.start < $1.start }) else { return }
            targets = [block.line]
        } else {
            targets = Set(state.blocks.values.filter { tag == 10 || $0.level == tag }.map(\.line))
        }
        view.setFolds(item.tag > 0 ? state.collapsed.union(targets) : state.collapsed.subtracting(targets))
        view.scrollRangeToVisible(view.selectedRange())
    }
}
