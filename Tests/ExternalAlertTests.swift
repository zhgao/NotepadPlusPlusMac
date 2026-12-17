import AppKit

@main struct ExternalAlertTests {
    static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        application.finishLaunching()
        application.activate(ignoringOtherApps: true)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let files = (0..<3).map { root.appendingPathComponent("文件\($0).sql") }
        func write(_ i: Int, _ value: String) {
            try! Data(value.utf8).write(to: files[i], options: .atomic)
        }
        for i in files.indices { write(i, "original\(i)") }
        let app = App()
        app.sessionDirectoryOverride = root
        app.sessionPersistenceEnabled = false
        app.recoveryDiscoveryEnabled = false
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 320),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.openFiles(files)
        app.newDocument(nil)
        let editors = app.editors
        app.window.makeKeyAndOrderFront(nil)
        func pump() {
            if let event = application.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01),
                                                  inMode: .default, dequeue: true) { application.sendEvent(event) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        let launch = Date().addingTimeInterval(5)
        while !app.window.isKeyWindow && Date() < launch { pump() }
        precondition(app.window.isKeyWindow)
        app.window.delegate = app
        app.tabs.delegate = app
        // Exercise real NSAlert buttons, without either change-handler override.
        func check(_ choices: [String], beforeClick: @escaping (Int, [NSButton]) -> Void = { _, _ in }) {
            let deadline = Date().addingTimeInterval(8)
            var index = 0
            func buttons(_ view: NSView) -> [NSButton] {
                if let button = view as? NSButton { return [button] }
                return view.subviews.flatMap(buttons)
            }
            let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated {
                    precondition(Date() < deadline, "External alert timed out")
                    guard let content = NSApp.modalWindow?.contentView else { return }
                    let actions = buttons(content)
                    precondition(index < choices.count, "Unexpected alert: \(actions.map(\.title))")
                    guard let button = actions.first(where: { $0.title == choices[index] }) else {
                        fatalError("Expected \(choices[index]), found \(actions.map(\.title))")
                    }
                    precondition(button.isEnabled)
                    beforeClick(index, actions)
                    index += 1
                    button.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            defer { timer.invalidate() }
            // A closed modal panel may leave the test host without a key window.
            // Reactivate it just as the user would before the next check.
            app.window.makeKeyAndOrderFront(nil)
            app.checkOpenFilesForChanges()
            repeat {
                pump()
                if index < choices.count && !app.window.isKeyWindow && application.modalWindow == nil {
                    app.window.makeKeyAndOrderFront(nil)
                }
            } while (index < choices.count || app.externalCheckRunning) && Date() < deadline
            precondition(index == choices.count && !app.externalCheckRunning,
                         "choices \(choices), clicked \(index), key \(app.window.isKeyWindow), current \(app.current)")
            pump()
        }
        editors[1].insertText("草稿", replacementRange: NSRange(location: 0, length: 0))
        write(0, "one")
        write(1, "two")
        try fm.removeItem(at: files[2])
        check(["重新载入未编辑的文件（1）"])
        precondition(app.current == 3 && editors[0].string == "one" && editors[2].string == "original2")
        precondition(editors[1].string == "草稿original1" && app.documents[1].dirty)
        write(1, "three")
        check(["全部保留"]) { _, buttons in
            precondition(buttons.contains { $0.title == "重新载入未编辑的文件（0）" && !$0.isEnabled })
        }
        write(0, "next")
        write(1, "four")
        check(["逐项查看…", "从磁盘重新载入", "保留当前内容"]) { index, buttons in
            if index == 2 { precondition(buttons.contains { $0.hasDestructiveAction && $0.title.contains("放弃本地") }) }
        }
        precondition(editors[0].string == "next" && editors[1].string == "草稿original1")
        // An approval of version five must never discard a draft for version six.
        write(1, "five")
        check(["放弃本地更改并重新载入", "保留当前内容"]) { index, _ in
            if index == 0 { write(1, "six") }
        }
        precondition(editors[1].string == "草稿original1" && app.documents[1].dirty)
        write(1, "seven")
        check(["放弃本地更改并重新载入"]) { _, _ in
            editors[1].insertText("新", replacementRange: NSRange(location: 0, length: 0))
        }
        precondition(editors[1].string == "新草稿original1" && app.documents[1].dirty)
        write(1, "eight")
        check(["放弃本地更改并重新载入"])
        precondition(editors[1].string == "eight" && !app.documents[1].dirty)
        precondition(app.documents[1].diskSnapshot == Data("eight".utf8))
        app.closeDocuments(Array(app.documents.indices), confirming: { _ in true })
    }
}
