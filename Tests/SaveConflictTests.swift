import AppKit

@main struct Tests {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("source.sql")
        let other = root.appendingPathComponent("other.sql")
        let link = root.appendingPathComponent("link.sql")
        let original = Data("SELECT 1".utf8), external = Data("SELECT 2".utf8), newer = Data("SELECT 3".utf8)
        try original.write(to: file)
        try newer.write(to: other)
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        let app = App()
        app.sessionDirectoryOverride = root
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
        app.openFiles([link])
        let i = app.current, doc = app.documents[i], editor = app.editors[i]
        let draft = "SELECT '本地草稿😀'"
        editor.string = draft
        doc.dirty = true
        var errors = [Error]()
        app.reportSaveError = { errors.append($0) }
        func blocked(_ change: FileChangeCheck.Result = .modified, _ action: @escaping () -> Void) {
            errors.removeAll()
            var confirms = 0
            app.confirmDiskOverwrite = { state in
                precondition(state == change)
                confirms += 1
                action()
                return true
            }
            precondition(!app.save(i, forcePanel: false))
            precondition(confirms == 1 && errors.count == 1 && doc.dirty && doc.diskSnapshot == original, "change=\(change) approvals=\(confirms) errors=\(errors)")
        }
        try external.write(to: file)
        blocked { try! newer.write(to: file) }
        precondition((try? Data(contentsOf: file)) == newer)
        blocked { try! newer.write(to: file, options: .atomic) }
        blocked { try! fm.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path) }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        blocked { try! fm.removeItem(at: file) }
        precondition(!fm.fileExists(atPath: file.path))
        errors.removeAll()
        app.confirmDiskOverwrite = { _ in preconditionFailure("Dangling link must not be replaced") }
        precondition(!app.save(i, forcePanel: false) && errors.count == 1 && doc.dirty)
        precondition((try? fm.destinationOfSymbolicLink(atPath: link.path)) != nil)
        doc.url = doc.diskTargetURL
        blocked(.missing) { try! external.write(to: file) }
        doc.url = link
        blocked {
            try! fm.removeItem(at: link)
            try! fm.createSymbolicLink(at: link, withDestinationURL: other)
        }
        precondition((try? Data(contentsOf: other)) == newer)
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        blocked { editor.string = "changed during prompt" }
        precondition(editor.string == "changed during prompt")
        editor.string = draft
        app.confirmDiskOverwrite = { _ in false }
        precondition(!app.save(i, forcePanel: false) && doc.dirty)
        app.writeDocument = { _, _, _ in throw POSIXError(.ENOSPC) }
        blocked {}
        precondition((errors.first as? POSIXError)?.code == .ENOSPC)
        precondition((try? Data(contentsOf: file)) == external && editor.string == draft)
        app.writeDocument = { data, destination, version in
            try newer.write(to: destination, options: .atomic)
            try FileSaveSafety.write(data, to: destination, expected: version)
        }
        blocked {}
        precondition((try? Data(contentsOf: file)) == newer)
        app.writeDocument = FileSaveSafety.write
        app.confirmDiskOverwrite = { _ in true }
        precondition(app.save(i, forcePanel: false) && !doc.dirty && doc.diskSnapshot == Data(draft.utf8))
        precondition((try? Data(contentsOf: file)) == Data(draft.utf8))
        doc.url = doc.diskTargetURL
        try fm.removeItem(at: file)
        precondition(app.save(i, forcePanel: false))
        precondition((try? Data(contentsOf: file)) == Data(draft.utf8))
        do {
            try FileSaveSafety.create(newer, at: other)
            fatalError("Unexpected overwrite")
        } catch FileSaveSafety.SaveError.versionChanged {}
        precondition((try? Data(contentsOf: other)) == newer)
        let paths = try fm.contentsOfDirectory(atPath: root.path)
        precondition(!paths.contains(where: { $0.hasPrefix(".notemac-") }))
        print("Save conflicts, stale drafts, exclusive creation, permissions and disk failure passed")
    }
}
