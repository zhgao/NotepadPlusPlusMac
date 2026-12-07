import AppKit
@main struct Tests {
    static func wait(_ phase: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        precondition(condition(), "Live file-change check did not complete: \(phase)")
    }
    static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        application.finishLaunching()
        application.activate(ignoringOtherApps: true)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("monitor-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("document.txt"), original = Data("original".utf8)
        try original.write(to: file)
        let app = App()
        app.recoveryDiscoveryEnabled = false; app.sessionPersistenceEnabled = false
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs; app.window.delegate = app; app.tabs.delegate = app
        var observations: [FileChangeCheck.Result] = []
        app.externalChangeHandler = { document, _, result in
            precondition(document === app.documents[app.current])
            observations.append(result.state)
        }
        defer { app.externalChangeHandler = nil }
        app.fileMonitoringEnabled = true
        app.openFiles([file]); app.window.makeKeyAndOrderFront(nil)
        wait("key window") { app.window.isKeyWindow }
        let editor = app.editors[app.current], document = app.documents[app.current]
        try Data("changed 1".utf8).write(to: file, options: .atomic)
        wait("observation 1") { observations.count == 1 }
        precondition(observations[0] == .modified && editor.string == "original")
        editor.setSelectedRange(NSRange(location: 8, length: 0)); editor.insertText(" draft", replacementRange: editor.selectedRange())
        precondition(document.dirty && editor.string == "original draft")
        try Data("changed 2".utf8).write(to: file, options: .atomic)
        wait("observation 2") { observations.count == 2 }
        precondition(editor.string == "original draft" && document.diskSnapshot == original && document.dirty)
        app.checkCurrentFileForChanges()
        let settle = Date().addingTimeInterval(0.3)
        while Date() < settle { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(observations.count == 2, "The same disk version was reported repeatedly")
        try FileManager.default.removeItem(at: file)
        wait("observation 3") { observations.count == 3 }
        precondition(observations[2] == .missing && editor.string == "original draft")
        try Data("recreated".utf8).write(to: file)
        wait("observation 4") { observations.count == 4 }
        precondition(observations[3] == .modified && editor.string == "original draft")
        try app.reloadFromDisk(app.current)
        precondition(editor.string == "recreated" && !document.dirty)
        app.closeDocuments(Array(app.documents.indices), confirming: { _ in true })
        try Data("closed".utf8).write(to: file, options: .atomic)
        let closed = Date().addingTimeInterval(0.3)
        while Date() < closed { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(observations.count == 4)
        print("Live App checks preserve dirty drafts, suppress repeated versions, handle missing/recreated files and release closed documents")
    }
}
