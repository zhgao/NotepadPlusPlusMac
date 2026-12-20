import AppKit

private final class FileDrag: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation = NSPoint.zero
    var draggedImageLocation = NSPoint.zero
    var draggedImage: NSImage?
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any?
    var draggingSequenceNumber = 1
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 2
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight = .none
    func resetSpringLoading() {}
}

@main struct FinderDropTests {
    static func main() throws {
        let application = NSApplication.shared
        let id = UUID().uuidString
        let defaults = UserDefaults(suiteName: id)!
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: root)
        }
        let large = root.appendingPathComponent("中文.sql")
        let small = root.appendingPathComponent("other.json")
        try Data(String(repeating: "SELECT 1;\n", count: 30000).utf8).write(to: large)
        try Data("{}".utf8).write(to: small)
        let app = App(viewPreferences: defaults)
        app.sessionPersistenceEnabled = false
        app.recoveryDiscoveryEnabled = false
        app.sessionDirectoryOverride = root
        app.application(application, open: [large, small])
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let editor = app.editors[0] as! SQLTextView
        precondition(app.fileOpening.active != nil && editor.registeredDraggedTypes.contains(.fileURL))
        editor.insertText("local", replacementRange: NSRange(location: 0, length: 0))
        let limit = Date().addingTimeInterval(8)
        while app.fileOpening.active != nil && Date() < limit {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        precondition(app.documents.count == 3 && app.documents[0].dirty && editor.string == "local")
        precondition(app.documents[1].url == large && app.documents[2].url == small)
        app.tabs.selectTabViewItem(at: 0)
        app.toggleReadOnly(nil)
        precondition(!editor.isEditable && editor.registeredDraggedTypes.contains(.fileURL))
        let drag = FileDrag()
        drag.draggingDestinationWindow = app.window
        defer { drag.draggingPasteboard.releaseGlobally() }
        drag.draggingPasteboard.writeObjects([root as NSURL, large as NSURL])
        drag.draggingSourceOperationMask = .move
        precondition(editor.draggingEntered(drag).isEmpty && !editor.performDragOperation(drag))
        precondition(!app.tabs.performDragOperation(drag))
        drag.draggingSourceOperationMask = .copy
        precondition(editor.draggingEntered(drag) == .copy && editor.draggingUpdated(drag) == .copy)
        precondition(editor.prepareForDragOperation(drag) && editor.performDragOperation(drag))
        precondition(app.current == 1 && app.documents.count == 3 && editor.string == "local")
        precondition(app.workspaceSidebar?.roots.first?.url == root)
        drag.draggingPasteboard.clearContents()
        drag.draggingPasteboard.writeObjects([small as NSURL])
        precondition(app.tabs.draggingEntered(drag) == .copy && app.tabs.draggingUpdated(drag) == .copy)
        precondition(app.tabs.performDragOperation(drag) && app.current == 2 && app.documents.count == 3)
        app.tabs.selectTabViewItem(at: 0)
        app.toggleReadOnly(nil)
        editor.undoManager?.undo()
        precondition(editor.string.isEmpty)
        app.window.orderOut(nil)
    }
}
