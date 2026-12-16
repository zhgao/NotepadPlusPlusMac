import AppKit
import Darwin

@main struct CrashRecoveryTests {
    static func main() throws {
        let args = CommandLine.arguments
        let fm = FileManager.default
        let writer = args.count == 2
        let root = writer ? URL(fileURLWithPath: args[1], isDirectory: true) : fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let directory = root.appendingPathComponent("Recovery")
        let file = root.appendingPathComponent("query.sql")
        let original = Data("SELECT 1".utf8)
        let draft = "草稿🙂\n第二行"
        let sql = "SELECT 42"
        var backward = MultiSelection.Selection(NSRange(location: 0, length: 6))
        backward.anchor = 6
        backward.head = 0
        backward.preferredColumn = 7
        let selections = [backward, MultiSelection.Selection(NSRange(location: 7, length: 2))]
        let suite = "CrashTest." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        _ = NSApplication.shared
        let app = App(viewPreferences: prefs)
        app.sessionDirectoryOverride = root
        app.sessionPersistenceEnabled = false
        app.recoveryDiscoveryEnabled = writer
        defer {
            prefs.removePersistentDomain(forName: suite)
            if !writer { try? fm.removeItem(at: root) }
        }
        if writer {
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            app.newDocument(nil)
            app.editors[1].string = draft
            app.editors[1].didChangeText()
            app.openFiles([file])
            app.editors[2].string = sql
            app.editors[2].didChangeText()
            app.tabs.selectTabViewItem(at: 1)
            app.editors[1].setSelectedRange(NSRange(location: 2, length: 2))
            // Wait for the real two-second timer, then change only metadata.
            var changed = false
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline {
                _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
                guard let url = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "json" }),
                      let snapshot = try? RecoveryStore.load(from: url), snapshot.documents.count == 2 else { continue }
                if !changed {
                    (app.editors[2] as! SQLTextView).setEditingSelections(selections)
                    app.documents[1].bookmarks.toggle(1)
                    app.toggleReadOnly(nil)
                    changed = true
                } else if snapshot.documents[0].readOnly == true && snapshot.documents[0].bookmarks == [1] {
                    // No cleanup or termination delegate is allowed to run.
                    kill(getpid(), SIGKILL)
                }
            }
            fatalError("Recovery timer did not persist both snapshots")
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try original.write(to: file)
        let child = Process()
        child.executableURL = URL(fileURLWithPath: args[0])
        child.arguments = [root.path]
        try child.run(); child.waitUntilExit()
        precondition(child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGKILL)
        let found = try RecoveryStore.abandoned(in: directory)
        precondition(found.count == 1)
        let snapshot = try RecoveryStore.load(from: found[0])
        precondition(snapshot.selectedIndex == 0 && snapshot.documents.map(\.text) == [draft, sql])
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        app.editors[0].string = "existing"
        app.restoreSnapshot(snapshot, associateOriginals: false)
        precondition(app.editors.map(\.string) == ["existing", draft, sql])
        precondition(app.current == 1 && app.editors[1].selectedRange() == NSRange(location: 2, length: 2))
        precondition(app.documents[1].bookmarks.lines == [1] && !app.editors[1].isEditable)
        precondition((app.editors[2] as! SQLTextView).multipleSelections == selections)
        precondition(app.documents[2].language == .sql && app.documents[2].url == nil)
        precondition(app.documents[1].dirty && app.documents[2].dirty)
        let bytes = try Data(contentsOf: file)
        precondition(bytes == original)
        var bad = RecoveryDocument(originalPath: nil, text: "🙂", cursor: 1)
        bad.selectionLength = Int.max
        bad.bookmarks = [-1, 0, 0, Int.max]
        let legacy = RecoverySnapshot(version: 1, savedAt: Date(), documents: [bad], selectedIndex: Int.max)
        app.restoreSnapshot(legacy, associateOriginals: false)
        precondition(app.current == 3 && app.editors[3].selectedRange() == NSRange(location: 0, length: 2))
        precondition(app.documents[3].bookmarks.lines == [0])
    }
}
