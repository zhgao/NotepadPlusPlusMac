import AppKit

struct FoldBlock {
    let line: Int
    let last: Int
    let level: Int
    let start: Int
    let hidden: Range<Int>

    static func parse(_ text: String, language: SyntaxLanguage, tokens: [SyntaxHighlighter.Token]) -> [FoldBlock] {
        guard language != .plain else { return [] }
        let metrics = TextMetrics(text), starts = metrics.starts
        var units = Array(text.utf16)
        var ends = [Int: Int]()
        func record(_ start: Int, _ end: Int) {
            if end > start { ends[start] = max(ends[start] ?? start, end) }
        }
        for token in tokens where token.kind == .comment || token.kind == .string {
            let a = token.range.location, b = NSMaxRange(token.range)
            record(metrics.lineNumber(at: a) - 1, metrics.lineNumber(at: b - 1) - 1)
            for i in a..<b where units[i] != 10 && units[i] != 13 { units[i] = token.kind == .comment ? 32 : 95 }
        }
        var stack: [(UInt16, Int)] = []
        var indentation: [(Int, Int)] = []
        var previous = -1
        for (line, start) in starts.enumerated() {
            var end = line + 1 < starts.count ? starts[line + 1] : units.count
            while end > start && [9,10,13,32].contains(units[end - 1]) { end -= 1 }
            guard end > start else { continue }
            if language == .python && stack.isEmpty {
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
                let c = units[i]
                switch c {
                case 123: stack.append((125, line))
                case 91: stack.append((93, line))
                case 40: stack.append((41, line))
                case 125,93,41:
                    if let top = stack.last, top.0 == c { record(top.1, line); stack.removeLast() }
                default:
                    if language == .sql && isWord(c) {
                        let a = i
                        while i < end && isWord(units[i]) { i += 1 }
                        let word = String(decoding: units[a..<i], as: UTF16.self).uppercased()
                        if word == "BEGIN" || word == "CASE" { stack.append((0, line)) }
                        else if word == "END", let top = stack.last, top.0 == 0 { record(top.1, line); stack.removeLast() }
                        continue
                    }
                }
                i += 1
            }
        }
        for item in indentation { record(item.1, previous) }
        var parents = [Int](), result = [FoldBlock]()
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

final class FoldLayout: NSObject, NSLayoutManagerDelegate {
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
        folding.blocks = Dictionary(uniqueKeysWithValues: blocks.map { ($0.line, $0) })
        if !folding.collapsed.isEmpty { setFolds([]) }
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    func setFolds(_ lines: Set<Int>) {
        guard let manager = layoutManager, let storage = textStorage else { return }
        let state = folding
        state.collapsed = lines
        state.hidden = IndexSet()
        state.lines = IndexSet()
        for line in lines.sorted() {
            guard let block = state.blocks[line], !state.lines.contains(line) else { continue }
            state.hidden.insert(integersIn: block.hidden)
            state.lines.insert(integersIn: (line + 1)...block.last)
            if block.hidden.contains(selectedRange().location) || NSIntersectionRange(selectedRange(), NSRange(block.hidden)).length > 0 {
                setSelectedRange(NSRange(location: block.start, length: 0))
            }
        }
        let all = NSRange(location: 0, length: storage.length)
        manager.invalidateGlyphs(forCharacterRange: all, changeInLength: 0, actualCharacterRange: nil)
        manager.invalidateLayout(forCharacterRange: all, actualCharacterRange: nil)
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    func revealFold(_ range: NSRange) {
        guard !folding.hidden.isEmpty, range.location != NSNotFound else { return }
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
