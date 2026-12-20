import AppKit

final class LogMonitor {
    static let deferredWarning = "正在核对日志编码，请确认当前显示的字符正确后再覆盖文件。"
    let wasEditable: Bool
    var paused = false
    var busy = false
    var pending = false
    var generation = 0
    var stamp: FileStamp?
    var message: String?
    var label: String { " " + (paused ? "跟随已暂停" : message ?? "监视中") + "  |" }

    init(_ editor: NSTextView) { wasEditable = editor.isEditable }

    enum Update {
        case unchanged(FileStamp)
        case waiting(String)
        case content(FileStamp, Data, String, Bool, String?)
    }

    // Compare the complete prefix off the main thread. A truncate-and-rewrite
    // can grow past the old end before a single watcher event arrives.
    static func read(_ url: URL, target: URL, stamp: FileStamp?, bytes: Data, format: TextFileCodec.Format) -> Update {
        guard url.standardizedFileURL.resolvingSymlinksInPath() == target,
              let before = FileStamp(target.path), (try? FileSaveSafety.version(at: target)) != nil else {
            return .waiting("等待原文件")
        }
        if before == stamp { return .unchanged(before) }
        guard let data = try? Data(contentsOf: target),
              let after = FileStamp(target.path), before.device == after.device, before.inode == after.inode,
              after.size >= data.count else { return .waiting("等待文件更新") }
        if data == bytes { return .unchanged(before) }
        let grew = !bytes.isEmpty && data.count > bytes.count && data.prefix(bytes.count) == bytes
        if grew && (format == .utf8 || format == .utf8BOM) {
            guard let extra = String(data: data.dropFirst(bytes.count), encoding: .utf8) else {
                return .waiting("等待完整字符或检查编码")
            }
            // Avoid decoding the entire log as GB18030 on every UTF-8 append.
            let warning = format == .utf8 && data.count >= 256 * 1024
                ? deferredWarning : TextFileCodec.warning(for: data, format: format)
            return .content(before, data, extra, true, warning)
        }
        let warning = TextFileCodec.warning(for: data, format: format)
        guard let text = TextFileCodec.decode(data, as: format) else {
            return .waiting("等待完整字符或检查编码")
        }
        if grew, let old = TextFileCodec.decode(bytes, as: format), text.utf8.starts(with: old.utf8) {
            let extra = String(decoding: text.utf8.dropFirst(old.utf8.count), as: UTF8.self)
            return .content(before, data, extra, true, warning)
        }
        return .content(before, data, text, false, warning)
    }
}

extension App {
    func validateLogAction(_ item: NSMenuItem) -> Bool? {
        let doc = documents.indices.contains(current) ? documents[current] : nil
        if item.action == #selector(toggleLogMonitor(_:)) {
            item.state = doc?.logMonitor == nil ? .off : .on
            return doc?.logMonitor != nil || (doc?.diskSnapshot != nil && doc?.dirty == false && !editors[current].hasMarkedText())
        }
        if item.action == #selector(pauseLogMonitor(_:)) {
            item.title = doc?.logMonitor?.paused == true ? "继续跟随" : "暂停跟随"
            return doc?.logMonitor != nil
        }
        guard doc?.logMonitor != nil else { return nil }
        if item.action == #selector(toggleReadOnly(_:)) { item.state = .on; return false }
        if [#selector(saveDocument(_:)), #selector(saveAs(_:)), #selector(renameFile(_:)),
            #selector(reloadDocument(_:)), #selector(convertEncoding(_:)), #selector(reopenEncoding(_:)),
            #selector(convertLineEndings(_:))].contains(item.action) { return false }
        return nil
    }

    @objc func toggleLogMonitor(_ sender: Any?) {
        guard documents.indices.contains(current) else { return }
        let i = current, doc = documents[i], editor = editors[i]
        if doc.logMonitor != nil {
            stopLogMonitor(i)
            checkCurrentFileForChanges()
            return
        }
        guard !doc.dirty, doc.diskSnapshot != nil, doc.diskTargetURL != nil, !editor.hasMarkedText() else { return }
        doc.logMonitor = LogMonitor(editor)
        editor.isEditable = false
        followEnd(editor)
        refresh()
        readLog(i)
    }

    func stopLogMonitor(_ i: Int) {
        guard let monitor = documents[i].logMonitor else { return }
        documents[i].logMonitor = nil
        editors[i].isEditable = monitor.wasEditable
        refreshDocumentList()
        updateStatus()
    }

    @objc func pauseLogMonitor(_ sender: Any?) {
        guard documents.indices.contains(current), let monitor = documents[current].logMonitor else { return }
        monitor.generation += 1
        monitor.paused.toggle()
        if !monitor.paused {
            followEnd(editors[current])
            readLog(current)
        }
        updateStatus()
    }

    private func followEnd(_ editor: NSTextView) {
        let end = NSRange(location: (editor.string as NSString).length, length: 0)
        editor.setSelectedRange(end)
        editor.scrollRangeToVisible(end)
    }

    func readLog(_ i: Int) {
        let doc = documents[i]
        guard let monitor = doc.logMonitor, !monitor.paused, !doc.dirty,
              let url = doc.url, let target = doc.diskTargetURL, let bytes = doc.diskSnapshot else { return }
        if monitor.busy { monitor.pending = true; return }
        monitor.busy = true
        let generation = monitor.generation, stamp = monitor.stamp, format = doc.format
        DispatchQueue.global(qos: .utility).async { [weak self, weak doc, weak monitor] in
            let change = LogMonitor.read(url, target: target, stamp: stamp, bytes: bytes, format: format)
            DispatchQueue.main.async { [weak self, weak doc, weak monitor] in
                guard let self, let doc, let monitor, doc.logMonitor === monitor,
                      let index = self.documents.firstIndex(where: { $0 === doc }) else { return }
                monitor.busy = false
                defer {
                    if monitor.pending { monitor.pending = false; self.readLog(index) }
                }
                let editor = self.editors[index]
                guard generation == monitor.generation, !monitor.paused, !doc.dirty,
                      doc.url == url, doc.diskTargetURL == target, doc.format == format,
                      !editor.isEditable, !editor.hasMarkedText() else { return }
                monitor.message = nil
                switch change {
                case .waiting(let message):
                    monitor.message = message
                    monitor.stamp = nil
                case .unchanged(let stamp): monitor.stamp = stamp
                case .content(let stamp, let data, let text, let append, let warning):
                    monitor.stamp = stamp
                    if append {
                        let end = NSRange(location: (editor.string as NSString).length, length: 0)
                        editor.textStorage?.replaceCharacters(in: end, with: text)
                    } else {
                        editor.string = text
                        doc.bookmarks.positions.removeAll()
                    }
                    doc.text = editor.string
                    doc.diskSnapshot = data
                    doc.encodingWarning = warning
                    doc.logEncodingWorker.invalidate()
                    if warning == LogMonitor.deferredWarning {
                        doc.logEncodingWorker.submit(after: 1) { [weak self, weak doc] in
                            let resolved = TextFileCodec.warning(for: data, format: format)
                            DispatchQueue.main.async { [weak self, weak doc] in
                                guard let self, let doc, doc.format == format,
                                      doc.encodingWarning == LogMonitor.deferredWarning,
                                      doc.diskSnapshot == data else { return }
                                doc.encodingWarning = resolved
                                self.updateStatus()
                            }
                        }
                    }
                    doc.lastNotifiedDiskChange = nil
                    editor.undoManager?.removeAllActions()
                    editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
                    self.clearSQLHighlight(editor)
                    self.scheduleSyntax(editor: editor, document: doc)
                    self.scheduleMetrics(editor: editor, document: doc)
                    self.followEnd(editor)
                }
                if index == self.current { self.updateStatus() }
            }
        }
    }
}
