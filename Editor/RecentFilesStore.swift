import Foundation

final class RecentFilesStore {
    private let defaults: UserDefaults
    private let key = "recentFilePaths"
    init(defaults: UserDefaults) { self.defaults = defaults }
    var paths: [String] { Array((defaults.stringArray(forKey: key) ?? []).filter { $0.hasPrefix("/") }.prefix(20)) }
    func note(_ url: URL) {
        guard url.isFileURL else { return }
        let path = url.standardizedFileURL.path
        let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
        let remaining = paths.filter {
            URL(fileURLWithPath: $0).standardizedFileURL.resolvingSymlinksInPath() != canonical
        }
        defaults.set(Array(([path] + remaining).prefix(20)), forKey: key)
    }
    func remove(_ url: URL) {
        defaults.set(paths.filter { $0 != url.standardizedFileURL.path }, forKey: key)
    }
    func clear() { defaults.removeObject(forKey: key) }
}
