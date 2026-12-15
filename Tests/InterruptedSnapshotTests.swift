import Darwin
import Foundation

@main struct InterruptedSnapshotTests {
    static func snapshot(_ text: String) -> RecoverySnapshot {
        var item = RecoveryDocument(originalPath: nil, text: text, language: "SQL", cursor: 2)
        item.bookmarks = [0]
        item.selectionLength = 2
        return RecoverySnapshot(version: 1, savedAt: Date(timeIntervalSince1970: 42),
                                documents: [item], selectedIndex: 0)
    }

    static func session(_ text: String) -> SavedSession {
        var item = SavedSession.Item(path: "", cursor: 2, language: "SQL")
        item.draft = snapshot(text).documents[0]
        return SavedSession(version: 2, items: [item], selectedPath: nil, selectedIndex: 0)
    }

    static func interruptWrite(in directory: URL, kind: String, fatal: Bool) throws {
        let url = directory.appendingPathComponent("draft.json")
        let lock = kind == "backup" ? try RecoverySessionLock(snapshotURL: url) : nil
        let store = kind == "session" ? try SessionStore(directory: directory) : nil
        defer { withExtendedLifetime(lock) {} }
        let large = String(repeating: "新草稿🙂", count: 20000)
        // Restrict only this disposable child. Exercise Foundation's real atomic
        // write, once with a fatal signal and once with a recoverable write error.
        var limit = rlimit(rlim_cur: 4096, rlim_max: 4096)
        signal(SIGXFSZ, fatal ? SIG_DFL : SIG_IGN)
        precondition(setrlimit(RLIMIT_FSIZE, &limit) == 0)
        do {
            if let store { try store.save(session(large)) }
            else { try RecoveryStore.save(snapshot(large), to: url) }
            fatalError("An oversized snapshot must not replace the last good copy")
        } catch {
            precondition(!fatal, "Expected an interrupted process, got \(error)")
        }
    }

    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 4 {
            try interruptWrite(in: URL(fileURLWithPath: args[1], isDirectory: true),
                               kind: args[2], fatal: args[3] == "fatal")
            return
        }
        let fm = FileManager.default
        for kind in ["backup", "session"] {
            for mode in ["fatal", "error"] {
                let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try fm.createDirectory(at: root, withIntermediateDirectories: false)
                defer { try? fm.removeItem(at: root) }
                let file = root.appendingPathComponent(kind == "backup" ? "draft.json" : "session.json")
                let old = "旧稿🙂\r\nSELECT 1"
                if kind == "backup" { try RecoveryStore.save(snapshot(old), to: file) }
                else { try SessionStore(directory: root).save(session(old)) }
                let baseline = try Data(contentsOf: file)
                let child = Process()
                child.executableURL = URL(fileURLWithPath: args[0])
                child.arguments = [root.path, kind, mode]
                try child.run()
                child.waitUntilExit()
                if mode == "fatal" {
                    precondition(child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGXFSZ,
                                 "Unexpected termination: \(child.terminationStatus)")
                } else {
                    precondition(child.terminationReason == .exit && child.terminationStatus == 0)
                }
                let after = try Data(contentsOf: file)
                precondition(after == baseline)
                if kind == "backup" {
                    let found = try RecoveryStore.abandoned(in: root)
                    precondition(found.count == 1 && found[0].lastPathComponent == "draft.json")
                    let recovered = try RecoveryStore.load(from: found[0])
                    precondition(recovered == snapshot(old))
                    try RecoveryStore.save(snapshot("next"), to: file)
                    let next = try RecoveryStore.load(from: file)
                    precondition(next == snapshot("next"))
                } else {
                    let store = try SessionStore(directory: root)
                    let recovered = try store.load()
                    precondition(recovered == session(old))
                    try store.save(session("next"))
                    let next = try store.load()
                    precondition(next == session("next"))
                }
            }
        }
    }
}
