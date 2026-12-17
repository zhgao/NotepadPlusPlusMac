import AppKit

@main struct SplitLinesTests {
    static func main() {
        let application = NSApplication.shared
        let suite = UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = App(viewPreferences: defaults)
        let oldMenu = application.mainMenu, oldDelegate = application.delegate
        application.delegate = app
        defer { application.delegate = oldDelegate; application.mainMenu = oldMenu }
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 280),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.makeMenu()
        app.newDocument(nil)
        let view = app.editors[0] as! SQLTextView, doc = app.documents[0]
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(view)
        app.window.displayIfNeeded()
        let menu = application.mainMenu!.items.first { $0.submenu?.title == "编辑" }!.submenu!
        let item = menu.items.first { $0.action == #selector(App.splitLines(_:)) }!
        precondition(LineSplitting.parseEdges("80 120，100") == [80,120,100])
        precondition(LineSplitting.parseEdges("0 2") == nil && LineSplitting.parseEdges("x") == nil)
        precondition(LineSplitting.parseEdges("") == [])
        let available = view.splitWidth
        precondition(available > 10 * view.cellWidth)
        let deadline = Date().addingTimeInterval(4)
        let timer = Timer(timeInterval: 0.04, repeats: true) { timer in
            precondition(Date() < deadline)
            guard let modal = NSApp.modalWindow, let content = modal.contentView else { return }
            func field(in view: NSView) -> NSTextField? {
                if let field = view as? NSTextField, field.isEditable { return field }
                for child in view.subviews {
                    if let result = field(in: child) { return result }
                }
                return nil
            }
            guard let input = field(in: content) else { return }
            timer.invalidate()
            input.stringValue = "8 12 4"
            NSApp.stopModal(withCode: .alertFirstButtonReturn)
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        app.configureVerticalEdges(nil)
        timer.invalidate()
        precondition(view.splitWidth == view.cellWidth * 4 && App(viewPreferences: defaults).verticalEdges == [8,12,4])
        let font = view.font!, cell = view.cellWidth
        func split(_ source: String, _ selection: NSRange, _ width: CGFloat) -> String {
            let plan = LineSplitting.plan(source, selection: selection, width: width, font: font, tabInterval: cell * 4)
            guard let plan else { return source }
            return (source as NSString).replacingCharacters(in: plan.range, with: plan.replacement)
        }
        let zero = NSRange(location: 0, length: 0)
        for eol in ["\n", "\r\n", "\r"] {
            let text = "abcdefgh" + eol + "12345678"
            precondition(split(text, zero, cell * 4) == "abcd" + eol + "efgh" + eol + "12345678")
            precondition(split(text, NSRange(location: 3, length: 5 + eol.utf16.count), cell * 4) ==
                         "abcd" + eol + "efgh" + eol + "12345678")
            precondition(split(text, NSRange(location: text.utf16.count, length: 0), cell * 4) ==
                         "abcdefgh" + eol + "1234" + eol + "5678")
        }
        let combined = "👩🏽‍💻e\u{301}中🙂"
        precondition(split(combined, zero, 1) == combined.map(String.init).joined(separator: "\n"))
        for text in ["  a b    cde    f", "a\tb\tcde", "中文文本🙂长行测试"] {
            let result = split(text, zero, 4 * cell)
            precondition(result.contains("\n") && result.replacingOccurrences(of: "\n", with: "").utf8.elementsEqual(text.utf8))
        }
        precondition(LineSplitting.plan("abcdef", selection: zero, width: 1, font: font, tabInterval: 4 * cell,
                                        cancelled: { true }) == nil)
        let stress = String(repeating: "abcdefgh\r\n", count: 10000)
        let all = NSRange(location: 0, length: stress.utf16.count)
        let result = split(stress, all, cell * 4)
        precondition(result == String(repeating: "abcd\r\nefgh\r\n", count: 10000))
        var calls = 0
        let cancelled = LineSplitting.plan(stress, selection: all, width: cell * 4, font: font, tabInterval: cell * 4) {
            calls += 1
            return calls >= 50
        }
        precondition(cancelled == nil && calls == 50)
        func wait() {
            let deadline = Date().addingTimeInterval(5)
            repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            while app.splitCancellation != nil && Date() < deadline
            precondition(app.splitCancellation == nil)
        }
        let original = "keep1234\nabcdefgh\r\n12345678\rtail"
        view.string = original
        let selection = NSRange(location: 10, length: 14)
        view.setSelectedRange(selection)
        doc.bookmarks.add(lines: [1,2,3])
        let marks = doc.bookmarks.positions
        precondition(app.validateMenuItem(item) && application.sendAction(item.action!, to: nil, from: item))
        wait()
        let expected = "keep1234\nabcd\r\nefgh\r\n1234\r5678\rtail"
        precondition(view.string == expected, view.string.debugDescription)
        precondition(view.selectedRange() == NSRange(location: 10, length: 17))
        precondition(doc.bookmarks.lines == [1,3,5])
        view.undoManager!.undo()
        precondition(view.string == original && view.selectedRange() == selection && doc.bookmarks.positions == marks)
        view.undoManager!.redo()
        precondition(view.string == expected)
        view.undoManager!.undo()
        app.splitLines(nil)
        view.setSelectedRange(zero)
        wait()
        precondition(view.string == original)
        view.isEditable = false
        precondition(!app.validateMenuItem(item))
        view.isEditable = true
        app.newDocument(nil)
        let second = app.editors[1] as! SQLTextView
        precondition(second.verticalEdges == [8,12,4])
        app.setVerticalEdges([])
        precondition(second.verticalEdges.isEmpty && view.verticalEdges.isEmpty)
        app.tabs.selectTabViewItem(at: 0)
        app.window.displayIfNeeded()
        // The ruler and scrollbars can resize the text area after tab activation.
        // Clearing guides must follow the current viewport, not its initial size.
        let padding = view.textContainerInset.width + view.textContainer!.lineFragmentPadding
        let currentWidth = view.visibleRect.width - 2 * padding
        precondition(currentWidth > 10 * view.cellWidth && view.splitWidth == currentWidth)
        app.window.setContentSize(NSSize(width: 410, height: 280))
        app.window.contentView?.layoutSubtreeIfNeeded()
        app.window.displayIfNeeded()
        precondition(view.splitWidth == view.visibleRect.width - 2 * padding && view.splitWidth < currentWidth)
        view.string = String(repeating: "abc", count: 100)
        view.setSelectedRange(zero)
        app.splitLines(nil)
        wait()
        precondition(view.string.contains("\n") && view.string.replacingOccurrences(of: "\n", with: "").count == 300)
    }
}
