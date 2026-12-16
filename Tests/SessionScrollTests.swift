import AppKit

@main struct SessionScrollTests {
    static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let text = String(repeating: "SELECT '中文🙂';\r\n", count: 3000)
        let starts = TextMetrics(text).starts
        let carets = [950, 951].map { MultiSelection.Selection(NSRange(location: starts[$0], length: 0)) }
        var draft = RecoveryDocument(originalPath: nil, text: text, cursor: starts[950])
        draft.selections = SavedSelections(carets)
        draft.scrollY = 15000
        var item = SavedSession.Item(path: "", cursor: starts[950], language: "SQL")
        item.draft = draft
        item.selections = draft.selections
        item.scrollY = draft.scrollY
        var session = SavedSession(version: 2, items: [item], selectedPath: nil)
        session.selectedIndex = 0
        try SessionStore(directory: root).save(session)
        let app = App(viewPreferences: defaults)
        app.sessionDirectoryOverride = root
        app.recoveryDiscoveryEnabled = false
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        func verify(_ editor: SQLTextView) {
            app.window.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            precondition(editor.multipleSelections == carets)
            precondition(abs(editor.visibleRect.minY - 15000) < 2, "scroll position: \(editor.visibleRect)")
        }
        verify(app.editors[app.current] as! SQLTextView)
        app.restoreDocuments([draft], associateOriginals: false)
        verify(app.editors[app.current] as! SQLTextView)
    }
}
