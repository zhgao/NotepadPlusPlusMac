import AppKit

@main struct Tests {
    static func main() throws {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("original.sql"), original = Data("SELECT 1".utf8)
        try original.write(to: file)
        let canonical = file.standardizedFileURL.resolvingSymlinksInPath()
        let saved = RecoveryDocument(originalPath: file.path, text: "SELECT 2", originalTargetPath: canonical.path, originalBytes: original, format: "utf8", language: "SQL", cursor: 4)
        let app = App(); app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false); app.newDocument(nil)
        let fallback = app.restoreDocuments([saved], associateOriginals: true); precondition(fallback == 0)
        let doc = app.documents[app.current], editor = app.editors[app.current]
        precondition(doc.url == file && doc.diskTargetURL == canonical && doc.diskSnapshot == original && doc.dirty && doc.language == .sql && editor.selectedRange().location == 4)
        let duplicate = app.restoreDocuments([saved], associateOriginals: true)
        precondition(duplicate == 1 && app.documents[app.current].url == nil && app.editors[app.current].string == "SELECT 2")
        try Data("SELECT 3".utf8).write(to: file)
        let changed = try FileChangeCheck.check(url: canonical, original: doc.diskSnapshot!); precondition(changed == .modified)
        let otherFile = root.appendingPathComponent("other.txt"), baseline = Data("baseline".utf8)
        try baseline.write(to: otherFile)
        let other = RecoveryDocument(originalPath: otherFile.path, text: "recovered", originalTargetPath: otherFile.standardizedFileURL.resolvingSymlinksInPath().path, originalBytes: baseline, format: "utf8", cursor: 2)
        precondition(app.restoreDocuments([other], associateOriginals: true) == 0)
        precondition(app.save(app.current, forcePanel: false))
        let savedBytes = try Data(contentsOf: otherFile); precondition(savedBytes == Data("recovered".utf8) && !app.documents[app.current].dirty)
        print("Recovery binding AppKit integration passed")
    }
}
