import Foundation

// Each process owns its own recovery file, so concurrent windows cannot overwrite
// one another's unsaved documents. These copies are never treated as originals.
struct RecoveryDocument: Codable, Equatable {
    let originalPath: String?
    let text: String
}

struct RecoverySnapshot: Codable, Equatable {
    let version: Int
    let savedAt: Date
    let documents: [RecoveryDocument]
}

enum RecoveryStore {
    static func save(_ snapshot: RecoverySnapshot, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let bytes = try JSONEncoder().encode(snapshot)
        try bytes.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    static func load(from url: URL) throws -> RecoverySnapshot {
        let snapshot = try JSONDecoder().decode(RecoverySnapshot.self, from: Data(contentsOf: url))
        guard snapshot.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return snapshot
    }
}
