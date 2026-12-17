import AppKit
import Darwin

extension App {
    func addFileActions(to menu: NSMenu) {
        func add(_ title: String, _ action: Selector, _ tag: Int = 0) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.tag = tag
        }
        menu.addItem(.separator())
        add("另存副本…", #selector(saveCopy(_:)))
        add("重命名…", #selector(renameFile(_:)))
        add("在 Finder 中显示", #selector(revealFile(_:)))
        add("复制完整路径", #selector(copyFileInfo(_:)), 0)
        add("复制文件名", #selector(copyFileInfo(_:)), 1)
        add("复制所在文件夹路径", #selector(copyFileInfo(_:)), 2)
        menu.addItem(.separator())
    }

    @objc func revealFile(_ sender: Any?) {
        guard documents.indices.contains(current), let url = documents[current].url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func copyFileInfo(_ sender: NSMenuItem) {
        copyFileInfo(sender, to: .general)
    }

    func copyFileInfo(_ sender: NSMenuItem, to pasteboard: NSPasteboard) {
        guard documents.indices.contains(current), let url = documents[current].url else { return }
        let strings = [url.path, url.lastPathComponent, url.deletingLastPathComponent().path]
        guard strings.indices.contains(sender.tag) else { return }
        pasteboard.clearContents()
        pasteboard.setString(strings[sender.tag], forType: .string)
    }

    @objc func saveCopy(_ sender: Any?) {
        guard documents.indices.contains(current) else { return }
        let doc = documents[current]
        let panel = NSSavePanel()
        panel.directoryURL = doc.url?.deletingLastPathComponent()
        panel.nameFieldStringValue = "副本-" + (doc.url?.lastPathComponent ?? "未命名.txt")
        guard panel.runModal() == .OK, let url = panel.url,
              let i = documents.firstIndex(where: { $0 === doc }) else { return }
        _ = save(i, forcePanel: false, copyTo: url)
    }

    // A different spelling, symlink or hard link may still refer to an open file.
    func validateCopyTarget(_ target: URL, version: FileSaveSafety.Version?) throws {
        for doc in documents {
            guard let source = doc.diskTargetURL else { continue }
            if source != target && doc.url?.standardizedFileURL != target {
                guard let version, let other = try FileSaveSafety.version(at: source),
                      version.device == other.device && version.inode == other.inode else { continue }
            }
            throw NSError(domain: "NoteMac", code: 11, userInfo: [NSLocalizedDescriptionKey: "副本不能覆盖已打开的文件，请使用其他文件名。"])
        }
    }

    @objc func renameFile(_ sender: Any?) {
        guard documents.indices.contains(current) else { return }
        let doc = documents[current]
        guard let url = doc.url else { return }
        let alert = NSAlert()
        alert.messageText = "重命名文件"
        alert.informativeText = "只更改磁盘文件名，当前未保存的修改仍保留在标签中。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.stringValue = url.lastPathComponent
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "重命名")
        alert.addButton(withTitle: "取消")
        do {
            let version = try FileSaveSafety.version(at: url)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try rename(doc, from: url, version: version, to: field.stringValue)
        } catch { NSAlert(error: error).runModal() }
    }

    func rename(_ doc: Document, from url: URL, version: FileSaveSafety.Version?, to name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.utf8.contains(0) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        guard documents.contains(where: { $0 === doc }), doc.url == url, let source = doc.diskTargetURL else {
            throw FileSaveSafety.SaveError.documentChanged
        }
        if name.utf8.elementsEqual(url.lastPathComponent.utf8) { return }
        let next = url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: false)
        let target = source.deletingLastPathComponent().appendingPathComponent(name, isDirectory: false)
        guard !documents.contains(where: { $0.diskTargetURL == target || $0.url == next }) else {
            throw CocoaError(.fileWriteFileExists)
        }
        _ = try FileSaveSafety.destination(for: url, expected: source)
        guard let version, try FileSaveSafety.version(at: url) == version,
              let bytes = doc.diskSnapshot, try Data(contentsOf: source) == bytes,
              try FileSaveSafety.version(at: source) == version else { throw FileSaveSafety.SaveError.versionChanged }
        guard renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        doc.url = next
        doc.diskTargetURL = target
        doc.lastNotifiedDiskChange = nil
        recentFilesStore?.remove(url)
        noteRecentFile(next)
        refresh()
        scheduleRecovery()
    }
}
