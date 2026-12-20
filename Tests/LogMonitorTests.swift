import AppKit
@main struct LogMonitorTests {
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
        let log = root.appendingPathComponent("日志.log"), file = root.appendingPathComponent("draft.sql")
        let start = String(repeating: "line\r\n", count: 160)
        try Data(start.utf8).write(to: log)
        try Data("SELECT 1".utf8).write(to: file)
        let app = App()
        app.sessionDirectoryOverride = root
        app.recoveryDiscoveryEnabled = false
        app.sessionPersistenceEnabled = false
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.window.delegate = app
        app.tabs.delegate = app
        app.makeMenu()
        let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "视图" }!
        let follow = menu.item(withTitle: "监视文件并跟随末尾")!
        let pause = menu.item(withTitle: "暂停跟随")!
        var alerts = [URL]()
        app.externalChangeHandler = { _, url, _ in alerts.append(url) }
        app.fileMonitoringEnabled = true
        app.openFiles([file, log])
        app.window.makeKeyAndOrderFront(nil)
        wait("key") { app.window.isKeyWindow }
        let doc = app.documents[1], editor = app.editors[1], draft = app.editors[0]
        draft.insertText(" local", replacementRange: NSRange(location: 8, length: 0))
        app.tabs.selectTabViewItem(at: 0)
        precondition(!app.validateMenuItem(follow))
        app.toggleLogMonitor(nil)
        precondition(app.documents[0].logMonitor == nil && draft.isEditable)
        app.tabs.selectTabViewItem(at: 1)
        precondition(app.validateMenuItem(follow) && !app.validateMenuItem(pause))
        menu.performActionForItem(at: menu.index(of: follow))
        wait("initial read") { doc.logMonitor?.stamp != nil }
        precondition(!editor.isEditable && app.validateMenuItem(pause))
        precondition(!app.save(1, forcePanel: false))
        precondition(app.sessionSnapshot(includingDrafts: false).items[1].readOnly == false)
        doc.bookmarks.add(lines: [1])
        func writer(_ command: String) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-ec", command, "log-test", log.path, file.path]
            try process.run()
            process.waitUntilExit()
            precondition(process.terminationStatus == 0)
        }
        try writer(#"printf '新增' >> "$1"; printf 'SELECT 2' > "$2""#)
        wait("concurrent changes") { editor.string == start + "新增" && alerts == [file] }
        precondition(draft.string == "SELECT 1 local" && app.documents[0].dirty)
        precondition(doc.bookmarks.lines == [1] && !doc.dirty)
        precondition(editor.selectedRange().location == (editor.string as NSString).length)
        precondition((editor.enclosingScrollView?.contentView.bounds.minY ?? 0) > 0)
        app.pauseLogMonitor(nil)
        try writer(#"printf 'paused' >> "$1"; printf 'SELECT 3' > "$2""#)
        wait("paused watcher") { alerts == [file, file] }
        precondition(editor.string == start + "新增" && app.validateMenuItem(pause) && pause.title == "继续跟随")
        app.pauseLogMonitor(nil)
        wait("catch up") { editor.string.hasSuffix("paused") }
        try writer(#"printf '\344' >> "$1""#)
        wait("partial code point") { doc.logMonitor?.message != nil }
        precondition(editor.string.hasSuffix("paused"))
        try writer(#"printf '\270\255' >> "$1""#)
        wait("completed character") { editor.string.hasSuffix("paused中") }
        try writer(#"printf 'short' > "$1""#)
        wait("truncate") { editor.string == "short" }
        precondition(doc.bookmarks.lines.isEmpty)
        app.tabs.selectTabViewItem(at: 0)
        try writer(#"mv "$1" "$1.old""#)
        wait("rotated out") { doc.logMonitor?.message == "等待原文件" }
        precondition(editor.string == "short")
        try writer(#"printf 'new log' > "$1""#)
        wait("recreated") { editor.string == "new log" }
        precondition(app.current == 0 && draft.string == "SELECT 1 local" && alerts == [file, file])
        app.tabs.selectTabViewItem(at: 1)
        try writer(#"printf 'pending' >> "$1""#)
        app.readLog(1)
        app.pauseLogMonitor(nil)
        wait("discard pending") { doc.logMonitor?.busy == false }
        precondition(editor.string == "new log")
        app.toggleLogMonitor(nil)
        wait("normal monitoring") { alerts.last == log }
        precondition(editor.isEditable && doc.logMonitor == nil && !doc.dirty)
        app.toggleReadOnly(nil)
        app.toggleLogMonitor(nil)
        wait("resume read only") { editor.string == "new logpending" }
        app.toggleLogMonitor(nil)
        precondition(!editor.isEditable && doc.diskSnapshot == Data("new logpending".utf8))
        let large = root.appendingPathComponent("large.log")
        let prefix = String(repeating: "line\n", count: 55000)
        try Data(prefix.utf8).write(to: large)
        app.openFiles([large])
        wait("large log open") { app.documents.count == 3 }
        let largeDoc = app.documents[2]
        app.toggleLogMonitor(nil)
        wait("large log ready") { largeDoc.logMonitor?.stamp != nil }
        let handle = try FileHandle(forWritingTo: large)
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: Data("first".utf8))
        wait("deferred encoding check") { largeDoc.encodingWarning == LogMonitor.deferredWarning }
        try handle.write(contentsOf: Data(" second".utf8))
        try handle.close()
        wait("second append") { app.editors[2].string.hasSuffix("first second") }
        app.toggleLogMonitor(nil)
        precondition(largeDoc.encodingWarning == LogMonitor.deferredWarning)
        wait("encoding check after stopping") { largeDoc.encodingWarning == nil }
        precondition(largeDoc.diskSnapshot == Data((prefix + "first second").utf8))
        app.closeDocuments(Array(app.documents.indices), confirming: { _ in true })
    }
}
