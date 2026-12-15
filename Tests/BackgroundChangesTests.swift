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
        let files = (0..<6).map { root.appendingPathComponent("file\($0).txt") }
        func write(_ index: Int, _ text: String) throws {
            try Data(text.utf8).write(to: files[index], options: .atomic)
        }
        for i in files.indices { try write(i, "original\(i)") }
        let app = App()
        app.recoveryDiscoveryEnabled = false
        app.sessionPersistenceEnabled = false
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.window.delegate = app
        app.tabs.delegate = app
        app.openFiles(files)
        app.newDocument(nil)
        let active = app.documents[app.current]
        let editors = app.editors
        func draft(_ i: Int) {
            editors[i].insertText("draft", replacementRange: NSRange(location: 0, length: 0))
            precondition(app.documents[i].dirty)
        }
        draft(1)
        for i in [0, 1, 3, 4, 5] { try write(i, "new\(i)") }
        try FileManager.default.removeItem(at: files[2])
        var batches: [[String]] = []
        app.externalBatchHandler = { changes in
            batches.append(changes.map { $0.url.lastPathComponent })
            switch batches.count {
            case 1:
                precondition(changes.count == 6 && changes[2].observation.state == .missing)
                draft(3)
                try! write(4, "newer4")
                app.closeDocuments([5], confirming: { _ in true })
                return .reloadClean
            case 2:
                precondition(batches.last == ["file4.txt"] && editors[4].string == "original4")
                return .keep
            default:
                return .reloadClean
            }
        }
        defer { app.externalBatchHandler = nil }
        app.fileMonitoringEnabled = true
        app.updateFileMonitoring()
        app.window.makeKeyAndOrderFront(nil)
        wait("batch and recheck") { batches.count >= 2 && !app.externalCheckRunning }
        precondition(app.documents[app.current] === active && app.documents.count == 6)
        precondition(editors[0].string == "new0" && app.documents[0].diskSnapshot == Data("new0".utf8))
        for i in [1, 3] {
            precondition(editors[i].string == "draftoriginal\(i)" && app.documents[i].dirty)
            precondition(app.documents[i].diskSnapshot == Data("original\(i)".utf8))
        }
        precondition(editors[2].string == "original2" && editors[4].string == "original4")
        try write(2, "restored")
        wait("watcher notices recreated background file") { editors[2].string == "restored" }
        precondition(batches.count == 3 && batches.last == ["file2.txt"])
        precondition(app.documents[app.current] === active)
        try write(0, "again")
        wait("second background edit") { editors[0].string == "again" }
        precondition(batches.count == 4 && batches.last == ["file0.txt"])
        app.closeDocuments(Array(app.documents.indices), confirming: { _ in true })
        print("Background batches preserve drafts, selection, removed files and newer disk versions")
    }
}
