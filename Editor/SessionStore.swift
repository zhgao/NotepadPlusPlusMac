import Foundation
import Darwin
import CryptoKit

struct SavedSession: Codable, Equatable {
    struct Item: Codable, Equatable {
        var path: String; let cursor: Int; let language: String
        var draft: RecoveryDocument?
        var encoding: String?
        var readOnly: Bool?
        var selectionLength: Int?
        var selections: SavedSelections?
        var scrollY: Double?
        var viewport: SavedViewport?
        let bookmarks: [Int]?
        let bookmarkFingerprint: String?
        init(path: String, cursor: Int, language: String, bookmarks: [Int]? = nil, bookmarkFingerprint: String? = nil) {
            self.path = path; self.cursor = cursor; self.language = language
            self.bookmarks = bookmarks; self.bookmarkFingerprint = bookmarkFingerprint
        }
    }
    let version: Int
    let items: [Item]
    let selectedPath: String?
    var selectedIndex: Int?
}

enum SessionFingerprint {
    static func of(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

final class SessionStore {
    private let file: URL
    private let lockFD: Int32
    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = directory.appendingPathComponent("session.lock")
        let fd = open(lock.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { let e = errno; close(fd); throw POSIXError(POSIXErrorCode(rawValue: e) ?? .EIO) }
        lockFD = fd; file = directory.appendingPathComponent("session.json")
    }
    deinit { flock(lockFD, LOCK_UN); close(lockFD) }
    func load() throws -> SavedSession? {
        do {
            let session = try JSONDecoder().decode(SavedSession.self, from: Data(contentsOf: file))
            guard [1, 2].contains(session.version) else { throw CocoaError(.fileReadCorruptFile) }
            return session
        } catch {
            let e = error as NSError
            if e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoSuchFileError { return nil }
            throw error
        }
    }
    func save(_ session: SavedSession) throws {
        try JSONEncoder().encode(session).write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
