import AppKit

extension App {
    @objc func cancelPreparingSave(_ sender: Any?) {
        guard documents.indices.contains(current) else { return }
        documents[current].cancelSavePreparation()
        updateStatus()
    }

    // Workers only prepare immutable bytes. The main thread owns document
    // identity, conflict decisions and the final version-checked publication.
    func prepareLargeSave(_ index: Int) -> Bool {
        guard documents.indices.contains(index) else { return false }
        let doc = documents[index], editor = editors[index]
        guard doc.dirty, doc.logMonitor == nil, let url = doc.url,
              let target = doc.diskTargetURL, let baseline = doc.diskSnapshot,
              (editor.textStorage?.length ?? 0) >= 256 * 1024 else { return false }
        let request = UUID(), format = doc.format
        let snapshot = (editor as? SQLTextView)?.committedString ?? editor.string
        let revision = doc.metricsGeneration
        let tracksChanges = (editor as? SQLTextView).map {
            $0.textStorage?.delegate === $0.folding && !$0.hasMarkedText() && $0.composition == nil
        } ?? false
        doc.pendingSave = request
        updateStatus()
        doc.saveWorker.submit(after: 0) { [weak self, weak doc, weak editor] in
            let prepared = Result { () throws -> (Data, FileSaveSafety.Version?, Bool) in
                _ = try FileSaveSafety.destination(for: url, expected: target)
                let version = try FileSaveSafety.version(at: target)
                guard let data = TextFileCodec.encode(snapshot, format: format) else {
                    throw NSError(domain: "NoteMac", code: 2, userInfo: [NSLocalizedDescriptionKey: "当前编码无法保存部分字符，请选择能保留全文的编码，例如 UTF-8。"])
                }
                let conflict = try FileChangeCheck.check(url: target, original: baseline) != .unchanged
                return (data, version, conflict)
            }
            DispatchQueue.main.async { [weak self, weak doc, weak editor] in
                guard let self, let doc, let editor, doc.pendingSave == request else { return }
                defer {
                    if doc.pendingSave == request { doc.pendingSave = nil }
                    self.updateStatus()
                }
                func validate() throws -> Int {
                    guard let i = self.documents.firstIndex(where: { $0 === doc }),
                          self.editors[i] === editor, doc.url == url, doc.diskTargetURL == target,
                          doc.diskSnapshot == baseline, doc.format == format, doc.logMonitor == nil,
                          !self.documents.contains(where: { $0 !== doc && $0.diskTargetURL == target }) else {
                        throw FileSaveSafety.SaveError.documentChanged
                    }
                    return i
                }
                func stillCurrent() -> Bool {
                    // The text storage delegate advances the revision for
                    // every character edit, including undo and direct edits.
                    if tracksChanges, doc.metricsGeneration == revision,
                       let view = editor as? SQLTextView, view.textStorage?.delegate === view.folding,
                       !view.hasMarkedText(), view.composition == nil { return true }
                    let text = (editor as? SQLTextView)?.committedString ?? editor.string
                    return (text as NSString).isEqual(to: snapshot)
                }
                do {
                    let i = try validate()
                    let (data, version, conflict) = try prepared.get()
                    if conflict {
                        // Reuse the normal overwrite dialog and its second disk
                        // check only if the requested revision is still current.
                        guard stillCurrent() else { throw FileSaveSafety.SaveError.documentChanged }
                        _ = self.save(i, forcePanel: false)
                        return
                    }
                    if let warning = doc.encodingWarning, data != baseline {
                        guard self.confirmEncoding(warning, document: doc), doc.pendingSave == request else { return }
                        _ = try validate()
                        guard stillCurrent() else { throw FileSaveSafety.SaveError.documentChanged }
                    }
                    _ = try FileSaveSafety.destination(for: url, expected: target)
                    try self.writeDocument(data, target, version)
                    doc.diskSnapshot = data
                    if data != baseline { doc.encodingWarning = nil }
                    doc.lastNotifiedDiskChange = nil
                    // Later keystrokes remain in the buffer and must still
                    // trigger recovery and the close confirmation.
                    doc.dirty = !stillCurrent()
                    self.noteRecentFile(url)
                    self.refresh()
                    self.scheduleRecovery()
                } catch {
                    if let report = self.reportSaveError { report(error) }
                    else { NSAlert(error: error).runModal() }
                }
            }
        }
        return true
    }
}
