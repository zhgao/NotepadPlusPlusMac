import Foundation
import Darwin

// Each process owns its own recovery file, so concurrent windows cannot overwrite
// one another's unsaved documents. These copies are never treated as originals.
struct RecoveryDocument: Codable, Equatable {
    let originalPath: String?
    let text: String
    let originalTargetPath: String?
    let originalBytes: Data?
    let format: String?
    let language: String?
    let cursor: Int?
    var selectionLength: Int?
    var selections: SavedSelections?
    var bookmarks: [Int]?
    var readOnly: Bool?
    var scrollY: Double?
    var viewport: SavedViewport?
    init(originalPath: String?, text: String, originalTargetPath: String? = nil, originalBytes: Data? = nil, format: String? = nil, language: String? = nil, cursor: Int? = nil) {
        self.originalPath = originalPath; self.text = text; self.originalTargetPath = originalTargetPath; self.originalBytes = originalBytes; self.format = format; self.language = language; self.cursor = cursor
    }
}

struct RecoverySnapshot: Codable, Equatable {
    let version: Int
    let savedAt: Date
    let documents: [RecoveryDocument]
    var selectedIndex: Int?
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
    // An unlocked marker proves that the process owning this session has ended.
    // Legacy backups have no marker and are deliberately left for manual recovery.
    static func abandoned(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return files.filter { url in
            guard url.pathExtension == "json" else { return false }
            let marker = url.deletingPathExtension().appendingPathExtension("lock")
            let fd = open(marker.path, O_RDWR | O_NOFOLLOW)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return false }
            defer { flock(fd, LOCK_UN) }
            guard let snapshot = try? load(from: url) else { return false }
            return !snapshot.documents.isEmpty
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

final class RecoverySessionLock {
    private let fd: Int32
    init(snapshotURL: URL) throws {
        try FileManager.default.createDirectory(at: snapshotURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let marker = snapshotURL.deletingPathExtension().appendingPathExtension("lock")
        let handle = open(marker.path, O_CREAT | O_RDWR | O_EXCL | O_NOFOLLOW, 0o600)
        guard handle >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard flock(handle, LOCK_EX | LOCK_NB) == 0 else { let error = errno; close(handle); throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO) }
        fd = handle
    }
    deinit { flock(fd, LOCK_UN); close(fd) }
}
