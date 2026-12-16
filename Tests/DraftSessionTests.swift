import AppKit

@main struct DraftSessionTests {
    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 1 {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try Data("SELECT 1".utf8).write(to: root.appendingPathComponent("query.sql"))
            try Data([0x4E, 0x2D, 0x65, 0x87]).write(to: root.appendingPathComponent("clean.txt"))
            for phase in ["write", "restore", "reopen", "failure"] {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: args[0])
                process.arguments = [phase, root.path]
                try process.run(); process.waitUntilExit()
                precondition(process.terminationStatus == 0, phase)
            }
            return
        }
        let app = NSApplication.shared
        let root = URL(fileURLWithPath: args[2], isDirectory: true)
        let suite = "DraftTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let delegate = App(viewPreferences: defaults)
        delegate.sessionDirectoryOverride = root
        delegate.recoveryDiscoveryEnabled = false
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let sql = root.appendingPathComponent("query.sql")
        let clean = root.appendingPathComponent("clean.txt")
        let draft = "草稿🙂\n第二行"
        let rectangle = MultiSelection.rectangle(draft, firstLine: 0, lastLine: 1, columns: 7..<9, tabWidth: 4)
        let carets = [0, 2].map { MultiSelection.Selection(NSRange(location: $0, length: 0)) }
        let menu = app.mainMenu!.items.compactMap(\.submenu).first { $0.title == "设置" }!
        let toggle = menu.items.first { $0.action == #selector(App.toggleKeepDrafts(_:)) }!
        precondition(delegate.validateMenuItem(toggle) && toggle.state == .off)
        delegate.toggleKeepDrafts(nil)
        precondition(delegate.validateMenuItem(toggle) && toggle.state == .on)
        if args[1] == "write" {
            delegate.editors[0].string = draft
            delegate.documents[0].dirty = true
            delegate.documents[0].bookmarks.toggle(1)
            delegate.openFiles([clean], preferred: .utf16BEPlain)
            delegate.openFiles([sql])
            (delegate.editors[1] as! SQLTextView).setEditingSelections(carets)
            delegate.editors[1].isEditable = false
            delegate.editors[2].string = "SELECT 42"
            delegate.documents[2].dirty = true
            delegate.newDocument(nil)
            delegate.editors[3].string = draft
            delegate.documents[3].dirty = true
            (delegate.editors[3] as! SQLTextView).setEditingSelections(rectangle)
            delegate.tabs.selectTabViewItem(at: 0)
            delegate.editors[0].setSelectedRange(NSRange(location: 2, length: 2))
        } else {
            precondition(delegate.editors.map(\.string) == [draft, "中文", "SELECT 42", draft])
            precondition(delegate.current == 0 && delegate.editors[0].selectedRange() == NSRange(location: 2, length: 2))
            precondition(delegate.documents[0].bookmarks.lines == [1] && delegate.documents[0].dirty)
            precondition(delegate.documents[1].format == .utf16BEPlain)
            precondition(!delegate.editors[1].isEditable && !delegate.documents[1].dirty)
            precondition(delegate.documents[2].url?.path == sql.path && delegate.documents[2].language == .sql && delegate.documents[2].dirty)
            precondition((delegate.editors[1] as! SQLTextView).multipleSelections == carets)
            let view = delegate.editors[3] as! SQLTextView
            precondition(view.multipleSelections == rectangle)
            if args[1] == "failure" {
                delegate.tabs.selectTabViewItem(at: 3)
                view.insertText("X", replacementRange: view.selectedRange())
                precondition(view.string == "草稿🙂 X\n第二行 X")
                view.undoManager!.undo()
                precondition(view.string == draft && view.multipleSelections == rectangle)
            }
            let disk = try Data(contentsOf: sql)
            precondition(disk == Data("SELECT 1".utf8))
        }
        if args[1] == "failure" {
            let file = root.appendingPathComponent("session.json")
            try FileManager.default.moveItem(at: file, to: root.appendingPathComponent("saved.json"))
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            var failed = false
            delegate.sessionSaveError = { _ in failed = true }
            precondition(delegate.applicationShouldTerminate(app) == .terminateCancel && failed)
            precondition(delegate.documents[0].dirty && delegate.editors[0].string == draft)
        } else { precondition(delegate.applicationShouldTerminate(app) == .terminateNow) }
    }
}
