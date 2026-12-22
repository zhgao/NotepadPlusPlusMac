import AppKit
import CryptoKit

extension App {
    enum ExternalChoice { case keep, reloadClean, review }

    struct ExternalChange {
        let id: UUID
        let url: URL
        let snapshot: Data
        let observation: FileChangeCheck.Observation
    }

    // Bind each decision to the local revision and disk version shown in the alert.
    private struct ReloadRequest {
        let change: ExternalChange
        let revision: Int
        let dirty: Bool
        let target: URL?
        let format: TextFileCodec.Format
    }

    private func request(for change: ExternalChange, allowDraft: Bool) -> ReloadRequest? {
        guard change.observation.state == .modified, let index = indexForChange(change),
              !editors[index].hasMarkedText() else { return nil }
        let doc = documents[index]
        guard allowDraft || !doc.dirty else { return nil }
        return ReloadRequest(change: change, revision: doc.metricsGeneration, dirty: doc.dirty,
                             target: doc.diskTargetURL, format: doc.format)
    }

    private func validIndex(_ request: ReloadRequest) -> Int? {
        guard let index = indexForChange(request.change), !editors[index].hasMarkedText() else { return nil }
        let doc = documents[index]
        guard doc.metricsGeneration == request.revision, doc.dirty == request.dirty,
              doc.format == request.format, doc.diskTargetURL == request.target else { return nil }
        return index
    }

    func checkCurrentFileForChanges() { checkOpenFilesForChanges(currentOnly: true) }

    // Keep a full recheck pending when focus changes during a read. A window
    // can regain key status before its modal session has finished unwinding.
    private func deferUntilForeground() {
        externalCheckPending = true
        guard deferredExternalCheck == nil else { return }
        let retry = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.deferredExternalCheck = nil
            // An inactive window is resumed by windowDidBecomeKey or
            // applicationDidBecomeActive. Never poll disk in the background.
            guard self.externalCheckPending, self.window?.isKeyWindow == true else { return }
            self.checkOpenFilesForChanges()
        }
        deferredExternalCheck = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: retry)
    }

    func checkOpenFilesForChanges(currentOnly: Bool = false, changedPaths: Set<String>? = nil) {
        func included(_ url: URL) -> Bool {
            externalCheckPending || changedPaths?.contains(url.standardizedFileURL.path) != false
        }
        for (index, doc) in documents.enumerated() where doc.logMonitor != nil && (!currentOnly || index == current) {
            if let url = doc.url, included(url) { readLog(index) }
        }
        let injectedHandler = externalBatchHandler != nil || externalChangeHandler != nil
        guard injectedHandler || (window?.isKeyWindow == true && NSApp.modalWindow == nil) else { deferUntilForeground(); return }
        guard !externalCheckRunning else { externalCheckPending = true; return }
        let onlyCurrent = currentOnly && !externalCheckPending
        deferredExternalCheck?.cancel()
        deferredExternalCheck = nil
        let selected = current
        let inputs = documents.enumerated().compactMap { index, doc -> (UUID, URL, Data)? in
            guard doc.logMonitor == nil, !onlyCurrent || index == selected, let url = doc.url, included(url), let snapshot = doc.diskSnapshot else { return nil }
            return (doc.id, url, snapshot)
        }
        externalCheckPending = false
        guard !inputs.isEmpty else { return }
        externalCheckRunning = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let results = inputs.compactMap { id, url, snapshot -> ExternalChange? in
                guard let observation = try? FileChangeCheck.observe(url: url, original: snapshot) else { return nil }
                return ExternalChange(id: id, url: url, snapshot: snapshot, observation: observation)
            }
            DispatchQueue.main.async { [weak self] in self?.handleChanges(results) }
        }
    }

    private func indexForChange(_ change: ExternalChange) -> Int? {
        documents.firstIndex { $0.logMonitor == nil && $0.id == change.id && $0.url == change.url && $0.diskSnapshot == change.snapshot }
    }

    private func finishChecking() {
        externalCheckRunning = false
        if externalCheckPending {
            externalCheckPending = false
            DispatchQueue.main.async { [weak self] in self?.checkOpenFilesForChanges() }
        }
    }

    private func handleChanges(_ results: [ExternalChange]) {
        let injectedHandler = externalBatchHandler != nil || externalChangeHandler != nil
        guard injectedHandler || (window?.isKeyWindow == true && NSApp.modalWindow == nil) else {
            externalCheckRunning = false
            deferUntilForeground()
            return
        }
        let changes = results.filter { change in
            guard let index = indexForChange(change) else { return false }
            let doc = documents[index]
            if change.observation.state == .unchanged {
                doc.lastNotifiedDiskChange = nil
                return false
            }
            return doc.lastNotifiedDiskChange != change.observation.signature
        }
        guard !changes.isEmpty else { finishChecking(); return }
        for change in changes {
            if let index = indexForChange(change) {
                documents[index].lastNotifiedDiskChange = change.observation.signature
            }
        }
        if let handler = externalChangeHandler {
            for change in changes {
                if let index = indexForChange(change) { handler(documents[index], change.url, change.observation) }
            }
            finishChecking()
            return
        }
        // A modal dialog may have delayed watcher callbacks. Check again after it closes.
        externalCheckPending = true
        let eligible = changes.compactMap { request(for: $0, allowDraft: false) }
        let choice = externalBatchHandler?(changes) ?? presentChanges(changes)
        switch choice {
        case .keep: break
        case .review:
            var approved = [ReloadRequest]()
            for change in changes {
                guard let index = indexForChange(change) else { continue }
                tabs.selectTabViewItem(at: index)
                let candidate = request(for: change, allowDraft: true)
                let alert = NSAlert()
                alert.messageText = change.observation.state == .missing ? "文件已从磁盘移除" : "文件已被其他程序修改"
                alert.informativeText = change.url.path
                alert.addButton(withTitle: "保留当前内容")
                if let candidate {
                    if candidate.dirty {
                        alert.alertStyle = .warning
                        alert.informativeText += "\n本地有未保存的编辑。重新载入会丢弃这些编辑，并清除撤销记录和书签。"
                    }
                    let button = alert.addButton(withTitle: candidate.dirty ? "放弃本地更改并重新载入" : "从磁盘重新载入")
                    button.hasDestructiveAction = candidate.dirty
                }
                if alert.runModal() == .alertSecondButtonReturn, let candidate,
                   validIndex(candidate) == current {
                    approved.append(candidate)
                }
            }
            reloadNext(approved[...], errors: [])
            return
        case .reloadClean:
            reloadNext(eligible[...], errors: [])
            return
        }
        finishChecking()
    }

    private func presentChanges(_ changes: [ExternalChange]) -> ExternalChoice {
        if changes.count == 1, indexForChange(changes[0]) == current { return .review }
        let alert = NSAlert()
        alert.messageText = "\(changes.count) 个已打开的文件在磁盘上发生变化"
        alert.informativeText = "批量重新载入会保留有未保存编辑、正在输入或已从磁盘移除的标签。"
        let list = NSTextView.scrollableTextView()
        list.frame = NSRect(x: 0, y: 0, width: 440, height: CGFloat(min(220, 44 * changes.count + 16)))
        if let text = list.documentView as? NSTextView {
            text.isEditable = false
            text.string = changes.map { change in
                let label = change.observation.state == .missing ? "已移除" :
                    (request(for: change, allowDraft: false) == nil ? "已修改，保留本地编辑" : "已修改")
                return "【\(label)】\(change.url.path)"
            }.joined(separator: "\n")
        }
        alert.accessoryView = list
        alert.addButton(withTitle: "全部保留")
        let count = changes.filter { request(for: $0, allowDraft: false) != nil }.count
        let reload = alert.addButton(withTitle: "重新载入未编辑的文件（\(count)）")
        reload.isEnabled = count > 0
        alert.addButton(withTitle: "逐项查看…")
        switch alert.runModal() {
        case .alertSecondButtonReturn: return .reloadClean
        case .alertThirdButtonReturn: return .review
        default: return .keep
        }
    }

    // Read one file at a time. Revalidate after the read so edits or tab reordering
    // during the batch cannot redirect a reload or discard new input.
    private func reloadNext(_ pending: ArraySlice<ReloadRequest>, errors: [String]) {
        var rest = pending
        while let request = rest.popFirst() {
            guard validIndex(request) != nil else { continue }
            let change = request.change, format = request.format, expected = request.target
            let remaining = rest
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let result = Result { () throws -> (URL, Data, String)? in
                    let target = try FileSaveSafety.destination(for: change.url, expected: expected)
                    let data = try Data(contentsOf: target)
                    guard Data(SHA256.hash(data: data)) == change.observation.signature else { return nil }
                    guard let text = TextFileCodec.decode(data, as: format) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
                    return (target, data, text)
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    var failures = errors
                    if let index = self.validIndex(request) {
                        switch result {
                        case .success(let loaded):
                            if let (target, data, text) = loaded { self.applyReload(index, target: target, data: data, text: text) }
                        case .failure(let error): failures.append("\(change.url.path) — \(error.localizedDescription)")
                        }
                    }
                    self.reloadNext(remaining, errors: failures)
                }
            }
            return
        }
        if !errors.isEmpty {
            let alert = NSAlert()
            alert.messageText = "以下文件无法重新载入，已保留原内容"
            alert.informativeText = errors.joined(separator: "\n")
            alert.runModal()
        }
        finishChecking()
    }
}
