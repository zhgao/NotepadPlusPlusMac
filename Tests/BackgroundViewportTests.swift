import AppKit

@main struct BackgroundViewportTests {
    static func main() throws {
        let application = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "keepDraftsOnQuit")
        let file = root.appendingPathComponent("large.sql")
        let row = "SELECT '中文🙂', 123 FROM t;\r\n"
        let text = String(repeating: row, count: 100_000)
        let bytes = Data(text.utf8)
        try bytes.write(to: file)
        func item(_ path: String, _ offset: Int, _ draft: String?) -> SavedSession.Item {
            var item = SavedSession.Item(path: path, cursor: 0, language: SyntaxLanguage.sql.rawValue,
                                         bookmarkFingerprint: path.isEmpty ? nil : SessionFingerprint.of(bytes))
            if let draft { item.draft = RecoveryDocument(originalPath: nil, text: draft, language: item.language, cursor: 0) }
            item.viewport = SavedViewport(x: 0, character: offset, fraction: 0.25, folds: [])
            item.scrollY = 500
            return item
        }
        let offsets = [134, 92345, 50789].map { $0 * row.utf16.count }
        let items = [item("", offsets[0], String(repeating: row, count: 400)),
                     item(file.path, offsets[1], nil), item("", offsets[2], text)]
        var session = SavedSession(version: 2, items: items, selectedPath: nil)
        session.selectedIndex = 0
        try SessionStore(directory: root).save(session)
        let app = App(viewPreferences: defaults)
        app.sessionDirectoryOverride = root
        app.recoveryDiscoveryEnabled = false
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        precondition(app.current == 0 && app.documents.count == 3)
        func settle() {
            app.window.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        }
        settle()
        func verify(_ i: Int) {
            app.tabs.selectTabViewItem(at: i)
            let view = app.editors[i] as! SQLTextView
            app.window.makeFirstResponder(view)
            settle()
            let actual = view.captureViewport()?.character
            precondition(actual == offsets[i], "tab \(i), expected \(offsets[i]), found \(String(describing: actual))")
            let layout = view.layoutManager!
            let glyph = layout.glyphIndexForCharacter(at: offsets[i])
            let rect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let top = view.visibleRect.minY - view.textContainerOrigin.y
            precondition(rect.minY <= top && top < rect.maxY)
            precondition(abs(top - rect.minY - rect.height * 0.25) < 1, "tab \(i), top \(top), rect \(rect), scale \(app.window.backingScaleFactor)")
            precondition(view.selectedRange().location == 0, "tab \(i), expected caret 0, found \(view.selectedRange()), font \(String(describing: view.font?.pointSize))")
        }
        for i in [0, 2, 1, 0] { verify(i) }
        app.window.setContentSize(NSSize(width: 730, height: 480))
        app.setEditorFontSize(19)
        // Save while both large tabs are still in the background. The draft
        // must retain its own reading position even before it is shown again.
        app.saveRecovery()
        let directory = root.appendingPathComponent("Recovery")
        let deadline = Date().addingTimeInterval(5)
        var recovered: RecoverySnapshot?
        while recovered == nil && Date() < deadline {
            if let file = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "json" }) {
                recovered = try? RecoveryStore.load(from: file)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        precondition(recovered?.documents.count == 2 && recovered?.documents.last?.viewport?.character == offsets[2])
        for i in [2, 1, 0] { verify(i) }
        let active = app.editors[0] as! SQLTextView
        let scroll = active.enclosingScrollView!
        active.zoomAnchor = (active.captureViewport()!, active.selectedRange(), active.multiRevision?())
        active.scheduleZoomCorrection()
        NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        precondition(active.zoomAnchor == nil)
        precondition(app.applicationShouldTerminate(application) == .terminateNow)
        let saved = try JSONDecoder().decode(SavedSession.self, from: Data(contentsOf: root.appendingPathComponent("session.json")))
        precondition(saved.items.map { $0.viewport?.character } == offsets.map(Optional.some))
    }
}
