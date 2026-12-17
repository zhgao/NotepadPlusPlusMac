import AppKit

// Run with swiftc -O and /usr/bin/time -l for whole-process peak RSS.
// Includes debounce, lookup, temporary attributes and synchronous AppKit display.
// Excludes initial file load, scrolling and physical display refresh.
@main struct SQLHighlightBenchmark {
    static func main() {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = App(viewPreferences: defaults)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        app.window.orderFront(nil)
        let editor = app.editors[0]
        let sql = String(repeating: "INSERT TOP (1) #t (id, label) VALUES (1, N'🙂甲')\r\n", count: 36000)
        let text = sql as NSString
        editor.string = sql
        app.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
        func marked(_ range: NSRange) -> Bool {
            editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: range.location, effectiveRange: nil) != nil
        }
        for option: NSString.CompareOptions in [[], .backwards] {
            let column = text.range(of: "label", options: option)
            let value = text.range(of: "N'🙂甲'", options: option)
            editor.scrollRangeToVisible(column)
            app.window.displayIfNeeded()
            var samples = [Double]()
            for count in 0..<10 {
                let reverse = !count.isMultiple(of: 2)
                let start = ProcessInfo.processInfo.systemUptime
                editor.setSelectedRange(NSRange(location: reverse ? value.location : column.location, length: 0))
                app.highlightSQL(editor, allowValue: reverse)
                precondition(!marked(column) && !marked(value))
                while !marked(column) || !marked(value) {
                    precondition(ProcessInfo.processInfo.systemUptime - start < 10)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.001))
                }
                app.window.displayIfNeeded()
                samples.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            }
            for direction in 0...1 {
                let times = stride(from: direction, to: samples.count, by: 2).map { samples[$0] }.sorted()
                print("column", column.location, "reverse", direction == 1, "median ms", times[2], "max ms", times.last!)
            }
        }
    }
}
