import Foundation
import Darwin

// Metadata is only a reason to recheck. AppKit still compares file contents
// against the document snapshot before offering a reload.
struct FileStamp: Equatable {
    let device: dev_t
    let inode: ino_t
    let size: off_t
    let modifiedSeconds: Int
    let modifiedNanoseconds: Int
    let changedSeconds: Int
    let changedNanoseconds: Int

    init?(_ path: String) {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        modifiedSeconds = info.st_mtimespec.tv_sec
        modifiedNanoseconds = info.st_mtimespec.tv_nsec
        changedSeconds = info.st_ctimespec.tv_sec
        changedNanoseconds = info.st_ctimespec.tv_nsec
    }
}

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
    private let onChange: (Set<String>) -> Void
    private let openWatch: (String) -> Int32
    private let auditInterval: DispatchTimeInterval?
    private var audit: DispatchSourceTimer?
    private var stamps: [String: FileStamp] = [:]

    convenience init(auditInterval: DispatchTimeInterval? = nil,
         openWatch: @escaping (String) -> Int32 = { open($0, O_EVTONLY | O_CLOEXEC) },
         onChange: @escaping () -> Void) {
        self.init(auditInterval: auditInterval, openWatch: openWatch, onPathsChanged: { _ in onChange() })
    }

    init(auditInterval: DispatchTimeInterval?,
         openWatch: @escaping (String) -> Int32 = { open($0, O_EVTONLY | O_CLOEXEC) },
         onPathsChanged: @escaping (Set<String>) -> Void) {
        self.openWatch = openWatch
        self.auditInterval = auditInterval
        self.onChange = onPathsChanged
        queue.setSpecific(key: queueKey, value: 1)
    }
    func setFiles(_ urls: [URL]) {
        let paths = Set(urls.filter(\.isFileURL).map { $0.standardizedFileURL.path })
        queue.async { [weak self] in
            guard let self, self.files != paths else { return }
            self.generation += 1; self.pending?.cancel(); self.pending = nil; self.burstDeadline = nil
            self.files = paths
            self.configureAudit()
            self.reconcile()
            if !paths.isEmpty { self.onChange(paths) }
        }
    }
    func stop() {
        if DispatchQueue.getSpecific(key: queueKey) != nil { stopOnQueue() }
        else { queue.sync { stopOnQueue() } }
    }
    deinit { stop() }
    private func snapshot() -> [String: FileStamp] {
        var current = [String: FileStamp]()
        for path in files { current[path] = FileStamp(path) }
        return current
    }

    // A parent notification can be lost during watch replacement, and
    // descriptor exhaustion can prevent both file and parent registration.
    private func configureAudit() {
        audit?.cancel()
        audit = nil
        stamps.removeAll()
        guard let interval = auditInterval, !files.isEmpty else { return }
        stamps = snapshot()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let run = generation
        timer.setEventHandler { [weak self] in
            guard let self, self.generation == run, self.pending == nil else { return }
            if self.snapshot() != self.stamps { self.scheduleChange() }
        }
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(100))
        audit = timer
        timer.resume()
    }

    private func stopOnQueue() {
        audit?.cancel()
        audit = nil
        stamps.removeAll()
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
            let descriptor = openWatch(path)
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
            var changed = self.files
            if self.audit != nil {
                let current = self.snapshot()
                changed = self.files.filter { self.stamps[$0] != current[$0] }
                self.stamps = current
            }
            self.reconcile()
            // A vnode notification with no metadata delta may still be a real write.
            self.onChange(changed.isEmpty ? self.files : changed)
        }
        pending = work
        queue.asyncAfter(deadline: deadline, execute: work)
    }
}
