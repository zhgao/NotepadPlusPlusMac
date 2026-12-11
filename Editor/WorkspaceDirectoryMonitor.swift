import Foundation
import Darwin

// Directory identity and timestamps filter neighbour-only events from the
// parent watches used to reconnect roots after deletion or replacement.
final class WorkspaceDirectoryMonitor {
    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let changedSeconds: Int
        let changedNanoseconds: Int
    }
    private let queue = DispatchQueue(label: "notepadmac.workspace-monitor", qos: .utility)
    private var urls: [URL] = []
    private var previous: [String: Stamp] = [:]
    private let onChange: () -> Void
    private lazy var watcher = FileSystemWatcher { [weak self] in
        self?.queue.async { [weak self] in self?.check() }
    }
    init(onChange: @escaping () -> Void) { self.onChange = onChange }
    func setDirectories(_ urls: [URL]) {
        let normalized = WorkspaceDirectory.roots(urls).sorted { $0.path < $1.path }
        queue.async { [weak self] in
            guard let self, self.urls != normalized else { return }
            let retained = Set(self.urls.map(\.path)).intersection(normalized.map(\.path))
            self.urls = normalized
            let current = self.stamps()
            let retainedChanged = retained.contains { self.previous[$0] != current[$0] }
            self.previous = current
            self.watcher.setFiles(normalized)
            // Changing the watch set must not discard a pending event for an
            // already-watched parent folder when a child is expanded.
            if retainedChanged { self.onChange() }
        }
    }
    private func stamps() -> [String: Stamp] {
        var result: [String: Stamp] = [:]
        for url in urls {
            var info = stat()
            if stat(url.path, &info) == 0 {
                result[url.path] = Stamp(device: info.st_dev, inode: info.st_ino,
                    modifiedSeconds: info.st_mtimespec.tv_sec, modifiedNanoseconds: info.st_mtimespec.tv_nsec,
                    changedSeconds: info.st_ctimespec.tv_sec, changedNanoseconds: info.st_ctimespec.tv_nsec)
            }
        }
        return result
    }
    private func check() {
        let current = stamps()
        guard current != previous else { return }
        previous = current
        if !urls.isEmpty { onChange() }
    }
}
