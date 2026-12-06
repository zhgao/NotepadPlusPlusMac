import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        for _ in 0..<3 { app.newDocument(nil) }
        let first = app.documents[0], middle = app.documents[1], last = app.documents[2]
        app.nextTab(nil)
        precondition(app.current == 0)
        app.previousTab(nil)
        precondition(app.current == 2)
        app.editors[0].string = "unsaved"
        first.dirty = true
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
