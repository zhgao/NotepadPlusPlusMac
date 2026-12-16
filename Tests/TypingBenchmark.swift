import AppKit

// Run in an optimized build. Times synchronous editor calls, excluding display refresh.
@main struct TypingBenchmark {
    static func main() throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(suite + ".sql")
        defer { try? FileManager.default.removeItem(at: url) }
        let text = String(repeating: "SELECT '中文🙂', 123 FROM t;\r\n", count: 200000)
        try Data(text.utf8).write(to: url)
        let app = App(viewPreferences: defaults)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        app.window.orderFront(nil)
        app.openFiles([url])
        let deadline = Date().addingTimeInterval(30)
        while (app.documents.count != 2 || app.documents[1].metrics == nil) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(app.documents.count == 2 && app.documents[1].metrics != nil)
        let editor = app.editors[1]
        func measure(_ name: String, count: Int, action: (Int) -> Void) {
            var times = [Double]()
            for i in 0..<count {
                let start = ProcessInfo.processInfo.systemUptime
                action(i)
                times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            }
            times.sort()
            print(name, "median ms", times[count / 2], "max ms", times.last!)
        }
        measure("caret", count: 40) { editor.setSelectedRange(NSRange(location: $0 % 5, length: 0)) }
        measure("insert", count: 30) { _ in editor.insertText("a", replacementRange: editor.selectedRange()) }
        precondition(editor.textStorage!.length == text.utf16.count + 30)
    }
}
