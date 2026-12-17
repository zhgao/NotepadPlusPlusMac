import AppKit

@main struct FileWatchAuditTests {
    static func wait(_ description: String, until done: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !done() && Date() < deadline {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(done(), description)
    }

    static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        application.finishLaunching()
        application.activate(ignoringOtherApps: true)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let url = root.appendingPathComponent("watched.txt")
        let original = Data("first".utf8)
        try original.write(to: url)
        let app = App()
        app.sessionDirectoryOverride = root
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.window.delegate = app
        app.openFiles([url])
        app.window.makeKeyAndOrderFront(nil)
        wait("window") { app.window.isKeyWindow }
        let doc = app.documents[app.current], editor = app.editors[app.current]
        editor.insertText(" draft", replacementRange: NSRange(location: 5, length: 0))
        precondition(doc.dirty)
        var changes = [FileChangeCheck.Result]()
        app.externalChangeHandler = { _, _, result in changes.append(result.state) }
        var notices = 0
        // Deny every registration, including the parent directory. No vnode
        // callback can accidentally make this test pass.
        let watcher = FileSystemWatcher(auditInterval: .milliseconds(120), openWatch: { _ in -1 }) {
            DispatchQueue.main.async {
                notices += 1
                app.checkOpenFilesForChanges()
            }
        }
        defer { watcher.stop() }
        watcher.setFiles([url])
        wait("initial check") { notices == 1 && !app.externalCheckRunning }
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 180),
                             styleMask: [.titled], backing: .buffered, defer: false)
        other.makeKeyAndOrderFront(nil)
        wait("other window active") { other.isKeyWindow && !app.window.isKeyWindow }
        try Data("other".utf8).write(to: url, options: .atomic)
        wait("deferred while away") { notices >= 2 && app.externalCheckPending }
        precondition(changes.isEmpty && !app.externalCheckRunning)
        other.orderOut(nil)
        app.window.makeKeyAndOrderFront(nil)
        wait("same-length atomic replacement") { changes == [.modified] }
        try fm.removeItem(at: url)
        wait("delete") { changes == [.modified, .missing] }
        try Data("third".utf8).write(to: url)
        wait("recreate") { changes == [.modified, .missing, .modified] }
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data("four!".utf8))
        try handle.close()
        wait("in-place overwrite") { changes.count == 4 && changes.last == .modified }
        let settled = notices
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        precondition(notices == settled && doc.dirty && editor.string == "first draft" && doc.diskSnapshot == original)
        watcher.setFiles([])
        try Data("ignored".utf8).write(to: url)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        precondition(notices == settled)
        watcher.setFiles([url])
        wait("resume") { notices > settled && !app.externalCheckRunning }
        watcher.stop()
        let stopped = notices
        try fm.removeItem(at: url)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        precondition(notices == stopped && editor.string == "first draft")
    }
}
