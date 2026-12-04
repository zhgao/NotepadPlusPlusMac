import Foundation

enum FileSaveSafety {
    enum SaveError: LocalizedError {
        case targetChanged
        var errorDescription: String? { "文件路径指向的目标已改变，请使用“另存为”选择保存位置。" }
    }
    static func destination(for url: URL, expected: URL?) throws -> URL {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        if let expected, target != expected { throw SaveError.targetChanged }
        return target
    }
}
