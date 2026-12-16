import AppKit

@main struct Tests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let view = app.editors[0], doc = app.documents[0], scroll = view.enclosingScrollView!
        let ruler = scroll.verticalRulerView as! LineRuler
        let layout = view.layoutManager!, container = view.textContainer!
        let text = String(repeating: "SELECT '示例😀', 12345;\r\n", count: 60_000)
        view.string = text
        app.scheduleSyntax(editor: view, document: doc)
        precondition(layout.allowsNonContiguousLayout)
        let metrics = TextMetrics(text)
        doc.metrics = metrics
        app.updateRuler(editor: view, document: doc)
        app.window.makeKeyAndOrderFront(nil)
        layout.ensureLayout(for: container)
        let image = NSImage(size: NSSize(width: 128, height: 300))
        image.lockFocus()

        func time(_ work: () -> Void) -> Double {
            var runs: [Double] = []
            for _ in 0..<5 {
                let start = ProcessInfo.processInfo.systemUptime
                work()
                runs.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            }
            return runs.sorted()[2]
        }
        for row in [0, 30_000, 59_970] {
            let glyph = layout.glyphIndexForCharacter(at: metrics.starts[row])
            let rect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: rect.minY))
            scroll.reflectScrolledClipView(scroll.contentView)
            let y = rect.midY + view.textContainerOrigin.y - scroll.contentView.bounds.origin.y
            precondition(y >= 0 && y < 300)
            let draw = time { ruler.drawHashMarksAndLabels(in: NSRect(x: 0, y: 0, width: ruler.ruleThickness, height: 300)) }
            let hit = time { precondition(ruler.line(at: y) == row) }
            print("row", row, "draw ms", draw, "hit ms", hit)
        }
        // Edit below the viewport, then scroll backwards and hit test before
        // the asynchronous index is ready. Alternate CRLF and two separate lines.
        let change = metrics.starts[50_000] + 1
        for row in [55_000, 20_000, 49_999] {
            var iteration = 0
            let elapsed = time {
                iteration += 1
                let split = iteration.isMultiple(of: 2)
                view.textStorage!.replaceCharacters(in: NSRange(location: change, length: 2),
                                                     with: split ? "\n\n" : "\r\n")
                let glyph = layout.glyphIndexForCharacter(at: metrics.starts[row])
                let rect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: rect.minY))
                scroll.reflectScrolledClipView(scroll.contentView)
                let y = rect.midY + view.textContainerOrigin.y - scroll.contentView.bounds.origin.y
                ruler.drawHashMarksAndLabels(in: NSRect(x: 0, y: 0, width: ruler.ruleThickness, height: 300))
                precondition(ruler.line(at: y) == row + (row > 50_000 ? (split ? 2 : 1) : 0))
            }
            print("edit + scroll + draw + hit ms", row, elapsed)
        }
        image.unlockFocus()
        // Identical UTF-16 length must not make an old row index valid.
        view.string = "ab\ncd"
        doc.metrics = TextMetrics(view.string)
        view.textStorage!.replaceCharacters(in: NSRange(location: 0, length: 5), with: "a\nb\nc")
        precondition(doc.metrics == nil)
        scroll.contentView.scroll(to: .zero)
        layout.ensureLayout(for: container)
        let y = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: 4), effectiveRange: nil).midY
        precondition(ruler.line(at: y + view.textContainerOrigin.y - scroll.contentView.bounds.origin.y) == 2)
        view.undoManager?.removeAllActions()
        doc.metrics = TextMetrics(view.string)
        func checkLastRow(_ row: Int) {
            layout.ensureLayout(for: container)
            let last = layout.glyphIndexForCharacter(at: view.textStorage!.length - 1)
            let rect = layout.lineFragmentRect(forGlyphAt: last, effectiveRange: nil)
            precondition(ruler.line(at: rect.midY + view.textContainerOrigin.y - scroll.contentView.bounds.origin.y) == row)
        }
        view.insertText("\r\n🙂\n", replacementRange: NSRange(location: 1, length: 1))
        checkLastRow(3)
        view.undoManager!.undo()
        precondition(view.string == "a\nb\nc")
        checkLastRow(2)
        view.undoManager!.redo()
        checkLastRow(3)
    }
}
