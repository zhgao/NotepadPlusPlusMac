import AppKit

@main struct Tests {
    static func main() throws {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let suite = "IsolatedWorkspaceLaunch." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("one.txt"), second = root.appendingPathComponent("two.sql")
        try Data("first\nline".utf8).write(to: first); try Data("SELECT 1".utf8).write(to: second)
        var initial: SessionStore? = try SessionStore(directory: root)
        var same = SavedSession.Item(path: first.path, cursor: 6, language: "普通文本", bookmarks: [1, 100, -1, 1],
                                     bookmarkFingerprint: SessionFingerprint.of(Data("first\nline".utf8)))
        var changed = SavedSession.Item(path: second.path, cursor: 3, language: "SQL", bookmarks: [0],
                                        bookmarkFingerprint: SessionFingerprint.of(Data("old content".utf8)))
        let carets = [6, 10].map { MultiSelection.Selection(NSRange(location: $0, length: 0)) }
        same.selections = SavedSelections(carets)
        changed.selections = SavedSelections([3, 7].map { MultiSelection.Selection(NSRange(location: $0, length: 0)) })
        try initial!.save(SavedSession(version: 1, items: [same, changed], selectedPath: first.path))
        initial = nil
        let delegate = App(viewPreferences: defaults); delegate.sessionDirectoryOverride = root; delegate.recoveryDiscoveryEnabled = false
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        precondition(delegate.documents.count == 3)
        guard let firstIndex = delegate.documents.firstIndex(where: { $0.url?.path == first.path }), let secondIndex = delegate.documents.firstIndex(where: { $0.url?.path == second.path }) else { fatalError("Session documents missing") }
        precondition(delegate.current == firstIndex && delegate.editors[firstIndex].selectedRange().location == 6)
        precondition(delegate.documents[secondIndex].language == .sql)
        precondition((delegate.editors[firstIndex] as! SQLTextView).multipleSelections == carets)
        precondition((delegate.editors[secondIndex] as! SQLTextView).multipleSelections == nil)
        precondition(delegate.documents[firstIndex].bookmarks.lines == [1] && delegate.documents[secondIndex].bookmarks.lines.isEmpty)
        delegate.tabs.selectTabViewItem(at: secondIndex); delegate.editors[secondIndex].setSelectedRange(NSRange(location: 5, length: 0))
        precondition(delegate.applicationShouldTerminate(application) == .terminateNow)
        let bytes = try Data(contentsOf: root.appendingPathComponent("session.json"))
        let saved = try JSONDecoder().decode(SavedSession.self, from: bytes)
        precondition(saved.selectedPath == second.path && saved.items.first(where: { $0.path == second.path })?.cursor == 5)
        let firstItem = saved.items.first(where: { $0.path == first.path })!
        precondition(firstItem.selections == same.selections)
        precondition(firstItem.bookmarks == [1] && firstItem.bookmarkFingerprint == SessionFingerprint.of(Data("first\nline".utf8)))
        print("Session restore and save integration passed")
    }
}
