import Foundation

@main struct Tests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("session.json")
        let snapshot = RecoverySnapshot(version: 1, savedAt: Date(timeIntervalSince1970: 1), documents: [RecoveryDocument(originalPath: "/tmp/原文件.sql", text: "SELECT '中文';\r\n"), RecoveryDocument(originalPath: nil, text: "未保存")])
        try RecoveryStore.save(snapshot, to: file)
        let restored = try RecoveryStore.load(from: file)
        precondition(restored == snapshot)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let newer = RecoverySnapshot(version: 1, savedAt: Date(timeIntervalSince1970: 2), documents: [])
        try RecoveryStore.save(newer, to: file)
        let replaced = try RecoveryStore.load(from: file)
        precondition(replaced == newer)
        print("Recovery storage tests passed")
    }
}
