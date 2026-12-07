import Foundation
import Darwin

// Queue-confined vnode watches. Directory watches reconnect file watches after atomic replacement.
final class FileSystemWatcher {
    private struct Identity: Equatable { let device: dev_t; let inode: ino_t }
    private struct Watch { let source: DispatchSourceFileSystemObject; let identity: Identity }
    private let queue = DispatchQueue(label: "notepadmac.file-monitor", qos: .utility)
    private let queueKey = DispatchSpecificKey<UInt8>()
    private var files: Set<String> = []
    private var watches: [String: Watch] = [:]
    private var pending: DispatchWorkItem?
    private var burstDeadline: DispatchTime?
    private var generation = 0
    private let onChange: () -> Void
    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        queue.setSpecific(key: queueKey, value: 1)
    }
    func setFiles(_ urls: [URL]) {
        let paths = Set(urls.filter(\.isFileURL).map { $0.standardizedFileURL.path })
        queue.async { [weak self] in
            guard let self, self.files != paths else { return }
            self.generation += 1; self.pending?.cancel(); self.pending = nil; self.burstDeadline = nil
            self.files = paths
            self.reconcile()
            if !paths.isEmpty { self.onChange() }
        }
    }
    func stop() {
        if DispatchQueue.getSpecific(key: queueKey) != nil { stopOnQueue() }
        else { queue.sync { stopOnQueue() } }
    }
    deinit { stop() }
    private func stopOnQueue() {
        generation += 1; pending?.cancel(); pending = nil; burstDeadline = nil; files = []
        for watch in watches.values { watch.source.cancel() }
        watches.removeAll()
    }
    private func identity(_ path: String) -> Identity? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return Identity(device: info.st_dev, inode: info.st_ino)
    }
    private func existingParent(of path: String) -> String? {
        var parent = URL(fileURLWithPath: path).deletingLastPathComponent()
        while true {
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: parent.path, isDirectory: &directory), directory.boolValue { return parent.path }
            let next = parent.deletingLastPathComponent()
            if next.path == parent.path { return nil }
            parent = next
        }
    }
    private func reconcile() {
        var desired: Set<String> = []
        for path in files {
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            for file in Set([path, resolved]) {
                if identity(file) != nil { desired.insert(file) }
                if let parent = existingParent(of: file) { desired.insert(parent) }
            }
        }
        for path in Array(watches.keys) {
            guard let watch = watches[path] else { continue }
            if !desired.contains(path) || identity(path) != watch.identity {
                watch.source.cancel(); watches.removeValue(forKey: path)
            }
        }
        for path in desired where watches[path] == nil {
            let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
            guard descriptor >= 0 else { continue }
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { close(descriptor); continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .extend, .attrib, .link, .rename, .delete, .revoke], queue: queue)
            source.setEventHandler { [weak self] in self?.scheduleChange() }
            source.setCancelHandler { close(descriptor) }
            watches[path] = Watch(source: source, identity: Identity(device: info.st_dev, inode: info.st_ino))
            source.resume()
        }
    }
    private func scheduleChange() {
        pending?.cancel()
        if burstDeadline == nil { burstDeadline = .now() + 1 }
        let deadline = min(DispatchTime.now() + 0.15, burstDeadline!)
        let run = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == run, !self.files.isEmpty else { return }
            self.pending = nil
            self.burstDeadline = nil
            self.reconcile()
            self.onChange()
        }
        pending = work
        queue.asyncAfter(deadline: deadline, execute: work)
    }
}
