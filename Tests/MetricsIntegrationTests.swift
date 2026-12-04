import AppKit

@main struct Tests {
    static func main() {
        let app = NSApplication.shared; app.setActivationPolicy(.regular)
        let delegate = App(); delegate.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        delegate.newDocument(nil)
        let editor = delegate.editors[0], doc = delegate.documents[0]
        editor.string = "first\r\nsecond"; delegate.scheduleMetrics(editor: editor, document: doc)
        // A same-length edit must invalidate the old index, even if its length matches.
        editor.string = "first\nsecond!"; delegate.scheduleMetrics(editor: editor, document: doc)
        precondition(doc.metrics == nil)
        let deadline = Date().addingTimeInterval(3)
        while doc.metrics == nil && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        guard let metrics = doc.metrics else { fatalError("Metrics did not update") }
        precondition(metrics.lineEnding == LineEnding.unix.rawValue && metrics.starts == [0, 6])
        editor.setSelectedRange(NSRange(location: 6, length: 0)); delegate.updateStatus()
        precondition(delegate.status.stringValue.contains("行：2") && delegate.status.stringValue.contains("列：1"))
        print("Metrics integration tests passed")
    }
}
