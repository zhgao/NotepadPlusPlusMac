import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.tabs.frame = app.window.contentView!.bounds
        app.window.contentView = app.tabs
        app.tabs.delegate = app
        app.window.makeKeyAndOrderFront(nil)
        for _ in 0..<3 { app.newDocument(nil) }
        let first = app.documents[0], middle = app.documents[1], last = app.documents[2]
        app.window.layoutIfNeeded()
        func point(for item: NSTabViewItem) -> NSPoint {
            for y in stride(from: 0.0, through: Double(app.tabs.bounds.height), by: 2) {
                for x in stride(from: 0.0, through: Double(app.tabs.bounds.width), by: 2) {
                    let point = NSPoint(x: x, y: y)
                    if app.tabs.tabViewItem(at: point) === item { return app.tabs.convert(point, to: nil) }
                }
            }
            fatalError("Tab label not visible")
        }
        let start = point(for: app.tabs.tabViewItem(at: 0))
        let end = point(for: app.tabs.tabViewItem(at: 2))
        func event(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        application.postEvent(event(.leftMouseUp, at: end), atStart: true)
        application.postEvent(event(.leftMouseDragged, at: end), atStart: true)
        app.tabs.mouseDown(with: event(.leftMouseDown, at: start))
        precondition(app.documents[2] === first && app.documents[0] === middle && app.documents[1] === last)
        precondition(app.current == 2)
        app.moveDocumentTab(from: 2, to: 0)
        app.tabs.selectTabViewItem(at: 2)
        app.nextTab(nil)
        precondition(app.current == 0)
        app.previousTab(nil)
        precondition(app.current == 2)
        app.editors[0].string = "unsaved"
        first.dirty = true
        let originalEditor = app.editors[0]
        originalEditor.setSelectedRange(NSRange(location: 3, length: 0))
        first.bookmarks.toggle(0)
        first.url = URL(fileURLWithPath: "/tmp/tab-order-test.sql")
        app.tabs.selectTabViewItem(at: 0)
        app.moveTabLeft(nil)
        precondition(app.documents[0] === first)
        app.moveTabRight(nil)
        precondition(app.current == 1 && app.documents[1] === first && app.editors[1] === originalEditor)
        precondition(originalEditor.string == "unsaved" && originalEditor.selectedRange().location == 3)
        precondition(first.dirty && first.bookmarks.lines == [0] && first.url?.lastPathComponent == "tab-order-test.sql")
        precondition((app.tabs.tabViewItem(at: 1).identifier as? Document) === first)
        app.moveTabLeft(nil)
        precondition(app.documents[0] === first && app.documents[1] === middle && app.documents[2] === last)
        var checked: [Int] = []
        app.closeDocuments([0, 1, 2]) { index in
            checked.append(index)
            return index != 1
        }
        precondition(checked == [0, 1] && app.documents.count == 3)
        precondition(app.documents[0] === first && app.editors[0].string == "unsaved" && first.dirty)
        first.dirty = false
        app.tabs.selectTabViewItem(at: 1)
        app.closeOtherTabs(nil)
        precondition(app.documents.count == 1 && app.documents[0] === middle)
        precondition(app.tabs.numberOfTabViewItems == 1 && app.editors.count == 1)
        app.closeAllTabs(nil)
        precondition(app.documents.count == 1 && app.documents[0] !== middle && app.documents[0] !== last)
        precondition(app.editors[0].string.isEmpty && !app.documents[0].dirty)
        print("Tab navigation, cancellation and bulk close tests passed")
    }
}
