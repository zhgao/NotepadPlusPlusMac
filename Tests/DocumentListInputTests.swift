import AppKit

@main struct DocumentListInputTests {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let suite = "NoteMac.ListInput." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "documentListVisible")
        let app = App(viewPreferences: defaults)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 540),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        app.tabs.delegate = app
        app.window.contentView = app.makeWorkspaceBody()
        for _ in 0..<4 { app.newDocument(nil) }
        app.window.makeKeyAndOrderFront(nil)
        app.window.layoutIfNeeded()
        let table = app.documentList!.table
        func event(_ type: NSEvent.EventType, _ row: Int) -> NSEvent {
            let rect = table.rect(ofRow: row)
            let point = table.convert(NSPoint(x: rect.minX + 20, y: rect.midY), to: nil)
            let mouse = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: app.window.windowNumber, context: nil,
                                      eventNumber: 1, clickCount: 1, pressure: 1)!
            if type == .otherMouseDown {
                let cg = mouse.cgEvent!
                cg.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                let result = NSEvent(cgEvent: cg)!
                precondition(table.row(at: table.convert(result.locationInWindow, from: nil)) == row, "middle coords \(result.locationInWindow) expected \(point)")
                return result
            }
            return mouse
        }
        precondition(table.numberOfRows == 4 && table.visibleRect.height > 0)
        precondition(table.row(at: table.convert(event(.leftMouseDown, 0).locationInWindow, from: nil)) == 0, "invalid event coordinates")
        table.mouseDown(with: event(.leftMouseDown, 0))
        precondition(app.current == 0, "selected=\(table.selectedRow) tab=\(app.current)")
        precondition(app.window.firstResponder === app.editors[0], "focus=\(String(describing: app.window.firstResponder))")
        let menu = table.menu(for: event(.rightMouseDown, 2))
        precondition(app.current == 2 && menu?.item(withTitle: "关闭") != nil)
        app.window.makeFirstResponder(table)
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        table.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!)
        precondition(app.current == 1 && app.window.firstResponder === app.editors[1])
        let removed = app.documents[3]
        let middle = event(.otherMouseDown, 3)
        precondition(middle.buttonNumber == 2)
        table.otherMouseDown(with: middle)
        precondition(!app.documents.contains { $0 === removed } && table.numberOfRows == 3)
        app.editors[1].insertText("保留草稿", replacementRange: NSRange(location: 0, length: 0))
        let deadline = Date().addingTimeInterval(4)
        var observed = false
        let timer = Timer(timeInterval: 0.05, repeats: true) { timer in
            precondition(Date() < deadline)
            guard NSApp.modalWindow != nil else { return }
            observed = true
            timer.invalidate()
            NSApp.stopModal(withCode: .alertSecondButtonReturn)
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        table.otherMouseDown(with: event(.otherMouseDown, 1))
        timer.invalidate()
        precondition(observed && app.documents.count == 3 && app.documents[1].dirty && app.editors[1].string == "保留草稿")
    }
}
