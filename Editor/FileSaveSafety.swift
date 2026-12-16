import Foundation
import Darwin

enum FileSaveSafety {
    enum SaveError: LocalizedError {
        case targetChanged, versionChanged, documentChanged, notRegular
        var errorDescription: String? {
            switch self {
            case .targetChanged: return "文件路径指向的目标已改变，请使用“另存为”选择保存位置。"
            case .versionChanged: return "保存期间磁盘文件或权限再次变化，已停止覆盖。请核对后重试或另存为。"
            case .documentChanged: return "保存期间标签、正文或编码发生变化。请检查当前内容并重新保存。"
            case .notRegular: return "目标不是普通文件，已停止保存。"
            }
        }
    }

    struct Version: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let mode: mode_t
        let seconds: Int
        let nanos: Int
    }

    static func version(at url: URL) throws -> Version? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            let code = errno
            if code == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw SaveError.notRegular }
        return Version(device: info.st_dev, inode: info.st_ino, size: info.st_size,
                       mode: info.st_mode, seconds: info.st_ctimespec.tv_sec, nanos: info.st_ctimespec.tv_nsec)
    }

    static func destination(for url: URL, expected: URL?) throws -> URL {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        if let expected, target != expected { throw SaveError.targetChanged }
        return target
    }

    // Only publish a complete new file. RENAME_EXCL refuses to overwrite a
    // document created by another process while the temporary file was written.
    static func create(_ data: Data, at url: URL) throws {
        let staging = url.deletingLastPathComponent().appendingPathComponent(".notemac-" + UUID().uuidString)
        let descriptor = open(staging.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var published = false
        defer { if !published { try? FileManager.default.removeItem(at: staging) } }
        try handle.write(contentsOf: data)
        try handle.close()
        guard renamex_np(staging.path, url.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST { throw SaveError.versionChanged }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        published = true
    }

    static func write(_ data: Data, to url: URL, expected: Version?) throws {
        guard try version(at: url) == expected else { throw SaveError.versionChanged }
        guard expected != nil else { return try create(data, at: url) }
        guard access(url.path, W_OK) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
        try data.write(to: url, options: .atomic)
    }
}
