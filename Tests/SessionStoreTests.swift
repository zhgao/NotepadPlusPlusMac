import Foundation

@main struct Tests {
    static func main() throws {
        if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "try-lock" {
            do { _ = try SessionStore(directory: URL(fileURLWithPath: CommandLine.arguments[2])); exit(1) }
            catch { return }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var store: SessionStore? = try SessionStore(directory: directory)
        let empty = try store!.load(); precondition(empty == nil)
        let saved = SavedSession(version: 1, items: [.init(path: "/tmp/中文.sql", cursor: 7, language: "SQL"), .init(path: "/tmp/t.txt", cursor: 0, language: "普通文本")], selectedPath: "/tmp/中文.sql")
        try store!.save(saved)
        let loaded = try store!.load(); precondition(loaded == saved)
        let oldJSON = Data("""
        {"version":1,"items":[{"path":"/tmp/old.txt","cursor":0,"language":"SQL"}],"selectedPath":null}
        """.utf8)
        let old = try JSONDecoder().decode(SavedSession.self, from: oldJSON)
        precondition(old.items[0].bookmarks == nil && old.items[0].bookmarkFingerprint == nil)
        let attrs = try FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent("session.json").path)
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        do { _ = try SessionStore(directory: directory); fatalError("Second writer acquired active lock") } catch {}
        let child = Process(); child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]); child.arguments = ["try-lock", directory.path]
        try child.run(); child.waitUntilExit(); precondition(child.terminationStatus == 0)
        store = nil
        let reopened = try SessionStore(directory: directory); let again = try reopened.load(); precondition(again == saved)
        print("Saved session and concurrent instance tests passed")
    }
}
