import AppKit

private final class Decline: NSObject, NSTextViewDelegate {
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool { false }
}

@main struct Tests {
    static func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.35)) }
    static func main() throws {
        _ = NSApplication.shared
        let suite = "FoldReplacement." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let app = App(viewPreferences: prefs)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 480),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        app.newDocument(nil)
        let views = app.editors.map { $0 as! SQLTextView }
        func install(_ text: String, _ view: SQLTextView, _ language: SyntaxLanguage, _ headers: Set<Int>) {
            let index = views.firstIndex(of: view)!
            app.documents[index].language = language
            view.string = text
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.folding.language = language
            view.installFolds(FoldBlock.parse(text, language: language, tokens: SyntaxHighlighter.tokens(in: text, language: language)))
            view.setFolds(headers)
            view.undoManager?.removeAllActions()
        }
        func check(_ view: SQLTextView, _ expected: Set<Int>, line: UInt = #line) {
            let fold = view.folding
            precondition(fold.collapsed == expected, "line \(line) expected \(expected), got \(fold.collapsed)")
            let metrics = TextMetrics(view.string)
            for header in expected {
                let block = fold.blocks[header]!
                precondition(block.start == metrics.starts[header])
                precondition(fold.hidden.contains(metrics.starts[header + 1]))
            }
            precondition(fold.replacementMap == nil && !fold.replayingReplacement)
        }
        for eol in ["\n", "\r", "\r\n"] {
            let source = ["-- old1", "BEGIN", "  CASE", "    WHEN n THEN '🙂'", "  END;", "END;",
                          "-- old2", "BEGIN", "  SELECT 1;", "END;", "-- old3"].joined(separator: eol)
            let swift = ["// old4", "func run() {", "  print(1)", "}", "// old5"].joined(separator: eol)
            install(source, views[0], .sql, [1, 2, 7])
            install(swift, views[1], .swift, [1])
            let plan = try BufferReplacement.prepare(app.replacementSnapshots(), query: "old([0-9])",
                replacement: "中文🙂$1" + eol + "-- extra", options: SearchOptions(regex: true), cancellation: SearchCancellation())
            guard case .applied = app.applyReplacementPlan(plan) else { preconditionFailure() }
            settle()
            check(views[0], [2, 3, 9])
            check(views[1], [2])
            views[0].undoManager!.undo()
            settle()
            precondition(views[0].string == source)
            check(views[0], [1, 2, 7])
            check(views[1], [2])
            views[0].undoManager!.redo()
            settle()
            precondition(views[0].string == plan.edits[0].replacement)
            check(views[0], [2, 3, 9])
            let inside = try BufferReplacement.prepare(app.replacementSnapshots(), query: "SELECT 1",
                replacement: "SELECT 2", options: SearchOptions(), cancellation: SearchCancellation())
            guard case .applied = app.applyReplacementPlan(inside) else { preconditionFailure() }
            settle()
            check(views[0], [2, 3])
        }
        let view = views[1]
        let local = "// foo🙂\nfunc a() {\n  print(1)\n}\n// foo"
        install(local, view, .swift, [1])
        let selection = NSRange(location: 3, length: 3)
        view.setSelectedRange(selection)
        let finder = SearchPanel(defaults: prefs) { view }
        finder.show()
        let panel = NSApp.windows.first { $0.title == "查找与替换" }!
        func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap { descendants($0) } }
        let controls = descendants(panel.contentView!)
        let fields = controls.compactMap { $0 as? NSTextField }.filter { $0.isEditable }
        fields[0].stringValue = "foo"
        fields[1].stringValue = "更长的内容"
        controls.compactMap { $0 as? NSButton }.first { $0.title == "全部替换" }!.performClick(nil)
        let end = Date().addingTimeInterval(6)
        while view.string == local && Date() < end { settle() }
        precondition(view.string == local.replacingOccurrences(of: "foo", with: "更长的内容"))
        settle()
        check(view, [1])
        view.undoManager!.undo()
        settle()
        precondition(view.string == local && view.selectedRange() == selection)
        check(view, [1])
        view.undoManager!.redo()
        settle()
        check(view, [1])
        panel.orderOut(nil)
        view.setSelectedRange((view.string as NSString).range(of: "print"))
        check(view, [])
        install(local, view, .swift, [1])
        let refusal = Decline()
        let document = BufferReplacement.Document(id: UUID(), text: local, editable: true, trackFolds: true)
        let edit = try BufferReplacement.prepare([document], query: "foo", replacement: "bar",
            options: SearchOptions(), cancellation: SearchCancellation()).edits[0]
        view.delegate = refusal
        precondition(!view.undoManager!.canUndo, "unexpected prior undo")
        precondition(!view.applyBufferReplacement(edit))
        settle()
        precondition(view.string == local && !view.undoManager!.canUndo)
        check(view, [1])
        view.delegate = app
        print("Cross-document SQL and Swift folds, nested blocks, changed bodies and undo/redo passed")
    }
}
