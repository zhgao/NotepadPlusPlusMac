import Foundation

enum RecoveryBinding {
    struct Target { let url: URL; let canonical: URL; let baseline: Data; let format: TextFileCodec.Format }
    // Never create or open a path merely because a backup mentions it. If its
    // original target cannot be verified, restore the text as an untitled copy.
    static func target(for document: RecoveryDocument, openTargets: [URL]) -> Target? {
        guard let path = document.originalPath, path.hasPrefix("/"),
              let targetPath = document.originalTargetPath, targetPath.hasPrefix("/"),
              let baseline = document.originalBytes, let formatName = document.format, let format = TextFileCodec.Format(rawValue: formatName) else { return nil }
        let url = URL(fileURLWithPath: path), canonical = url.standardizedFileURL.resolvingSymlinksInPath()
        let expected = URL(fileURLWithPath: targetPath).standardizedFileURL
        guard canonical == expected, !openTargets.contains(canonical),
              (try? canonical.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return Target(url: url, canonical: canonical, baseline: baseline, format: format)
    }
}
