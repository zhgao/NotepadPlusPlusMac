import AppKit

@main struct ViewportTests {
    static func main() throws {
        let application = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "keepDraftsOnQuit")
        let app = App(viewPreferences: defaults)
        app.sessionDirectoryOverride = root
        app.recoveryDiscoveryEnabled = false
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        func waitFor(_ predicate: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while !predicate() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            precondition(predicate())
        }
        let text = "func a() {\n if true {\n print(1)\n }\n}\n" +
            String(repeating: "// " + String(repeating: "中文🙂abc ", count: 50) + "\n", count: 160)
        let view = app.editors[0] as! SQLTextView
        view.string = text
        app.documents[0].language = .swift
        view.didChangeText()
        waitFor { view.folding.blocks.count == 2 }
        let offset = TextMetrics(text).starts[80]
        view.setSelectedRange(NSRange(location: offset, length: 0))
        view.setFolds([0, 1])
        let manager = view.layoutManager!
        manager.ensureLayout(for: view.textContainer!)
        let rect = manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: offset), effectiveRange: nil)
        app.window.displayIfNeeded()
        view.scroll(NSPoint(x: 240, y: rect.minY + view.textContainerOrigin.y + 3))
        app.window.displayIfNeeded()
        let original = view.captureViewport()!
        precondition(original.x > 100 && original.character == offset, "initial state \(original)")
        precondition(original.folds.count == 2)
        app.saveRecovery()
        let directory = root.appendingPathComponent("Recovery")
        var backup: RecoveryDocument?
        waitFor {
            if let file = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "json" }) {
                backup = try? RecoveryStore.load(from: file).documents.first
            }
            return backup != nil
        }
        precondition(backup?.viewport == original)
        precondition(app.applicationShouldTerminate(application) == .terminateNow)
        let saved = try JSONDecoder().decode(SavedSession.self, from: Data(contentsOf: root.appendingPathComponent("session.json")))
        precondition(saved.items.first?.viewport == original)
        let secondRoot = root.appendingPathComponent("reopened")
        try FileManager.default.createDirectory(at: secondRoot, withIntermediateDirectories: true)
        try SessionStore(directory: secondRoot).save(saved)
        let reopened = App(viewPreferences: defaults)
        reopened.sessionDirectoryOverride = secondRoot
        reopened.recoveryDiscoveryEnabled = false
        reopened.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let sessionView = reopened.editors[reopened.current] as! SQLTextView
        waitFor { sessionView.folding.collapsed == [0, 1] }
        let sessionState = sessionView.captureViewport()!
        precondition(sessionState.character == offset && abs(sessionState.x - original.x) < 2, "session \(sessionState)")
        app.setEditorFontSize(20)
        app.restoreDocuments([backup!], associateOriginals: false)
        let restored = app.editors[app.current] as! SQLTextView
        waitFor { restored.folding.collapsed == [0, 1] }
        let actual = restored.captureViewport()!
        precondition(actual.character == offset && abs(actual.x - original.x) < 2, "restored \(actual), expected \(original)")
        precondition(abs(restored.visibleRect.minY - backup!.scrollY!) > 100)
        app.window.setContentSize(NSSize(width: 720, height: 480))
        app.wrapsLines = true
        app.restoreDocuments([backup!], associateOriginals: false)
        let wrapped = app.editors[app.current] as! SQLTextView
        waitFor { wrapped.folding.collapsed == [0, 1] }
        let wrappedState = wrapped.captureViewport()!
        precondition(wrappedState.character == offset && wrappedState.x <= 0, "wrapped \(wrappedState)")
        app.restoreDocuments([backup!], associateOriginals: false)
        let scrolled = app.editors[app.current] as! SQLTextView
        let scroll = scrolled.enclosingScrollView!
        NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        scrolled.scroll(NSPoint(x: 0, y: 1200))
        waitFor { scrolled.folding.collapsed == [0, 1] }
        precondition(scrolled.visibleRect.minY < 2000)
        var plain = RecoveryDocument(originalPath: nil, text: text, language: SyntaxLanguage.plain.rawValue, cursor: offset)
        plain.viewport = backup!.viewport
        plain.viewport?.folds = []
        app.restoreDocuments([plain], associateOriginals: false)
        let unstyled = app.editors[app.current] as! SQLTextView
        waitFor { unstyled.pendingViewport == nil }
        precondition(unstyled.captureViewport()?.character == offset)
        app.restoreDocuments([backup!], associateOriginals: false)
        let moved = app.editors[app.current] as! SQLTextView
        let inside = (text as NSString).range(of: "print")
        moved.setSelectedRange(inside)
        waitFor { !moved.folding.blocks.isEmpty }
        precondition(moved.folding.collapsed.isEmpty && moved.selectedRange() == inside)
        app.restoreDocuments([backup!], associateOriginals: false)
        let changed = app.editors[app.current] as! SQLTextView
        changed.insertText("X", replacementRange: NSRange(location: offset, length: 0))
        waitFor { !changed.folding.blocks.isEmpty }
        precondition(changed.pendingViewport == nil && changed.folding.collapsed.isEmpty)
    }
}
