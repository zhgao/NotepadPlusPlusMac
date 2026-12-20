import AppKit

@main struct SaveBenchmark {
    static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = App()
        app.sessionPersistenceEnabled = false
        app.recoveryDiscoveryEnabled = false
        app.sessionDirectoryOverride = root
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        let file = root.appendingPathComponent("large.sql")
        let sample = String(repeating: "SELECT '中文🙂', 123 FROM t;\r\n", count: 200000)
        let data = Data(sample.utf8)
        try data.write(to: file)
        app.installFile(try PreparedFile(data: data, preferred: .utf8), url: file, canonical: file)
        let doc = app.documents[app.current], editor = app.editors[app.current]
        app.confirmAmbiguousEncoding = { _ in true }
        app.reportSaveError = { fatalError($0.localizedDescription) }
        var calls = [Double](), gaps = [Double](), totals = [Double]()
        func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }
        var writeTime = 0.0
        app.writeDocument = { data, url, version in
            let t = now()
            try FileSaveSafety.write(data, to: url, expected: version)
            writeTime = now() - t
        }
        if CommandLine.arguments.contains("--settle") {
            let t0 = now()
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
            print("first event loop before saving ms", now() - t0)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        }
        for i in 0..<6 {
            editor.insertText(String(i), replacementRange: NSRange(location: 0, length: 1))
            precondition(doc.dirty)
            let start = now()
            app.saveDocument(nil)
            var previous = now(), gap = previous - start
            let returned = gap
            while doc.dirty && now() - start < 10000 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.002))
                let t = now()
                gap = max(gap, t - previous)
                previous = t
            }
            let total = now() - start
            print(i, "return/gap/write/total ms", returned, gap, writeTime, total)
            if i > 0 {
                calls.append(returned)
                gaps.append(gap)
                totals.append(total)
            }
            precondition(!doc.dirty && (try? Data(contentsOf: file)) == Data(editor.string.utf8))
        }
        print("bytes", data.count, "warm median return/gap/total ms", calls.sorted()[2], gaps.sorted()[2], totals.sorted()[2], "max gap", gaps.max()!)
    }
}
