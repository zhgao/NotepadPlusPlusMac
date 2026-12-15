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

    func checkCurrentFileForChanges() { checkOpenFilesForChanges(currentOnly: true) }

    func checkOpenFilesForChanges(currentOnly: Bool = false) {
        guard window?.isKeyWindow == true, NSApp.modalWindow == nil else { return }
        guard !externalCheckRunning else { externalCheckPending = true; return }
        let selected = current
        let inputs = documents.enumerated().compactMap { index, doc -> (UUID, URL, Data)? in
            guard !currentOnly || index == selected, let url = doc.url, let snapshot = doc.diskSnapshot else { return nil }
            return (doc.id, url, snapshot)
        }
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
        documents.firstIndex { $0.id == change.id && $0.url == change.url && $0.diskSnapshot == change.snapshot }
    }

    private func finishChecking() {
        externalCheckRunning = false
        if externalCheckPending {
            externalCheckPending = false
            DispatchQueue.main.async { [weak self] in self?.checkOpenFilesForChanges() }
        }
    }

    private func handleChanges(_ results: [ExternalChange]) {
        guard window?.isKeyWindow == true, NSApp.modalWindow == nil else { finishChecking(); return }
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
        let eligible = changes.filter { eligibleIndex($0) != nil }
        let choice = externalBatchHandler?(changes) ?? presentChanges(changes)
        switch choice {
        case .keep: break
        case .review:
            for change in changes {
                guard let index = indexForChange(change) else { continue }
                tabs.selectTabViewItem(at: index)
                let alert = NSAlert()
                alert.messageText = change.observation.state == .missing ? "文件已从磁盘移除" : "文件已被其他程序修改"
                alert.informativeText = change.url.path
                alert.addButton(withTitle: "保留当前内容")
                if change.observation.state == .modified { alert.addButton(withTitle: "从磁盘重新载入…") }
                if alert.runModal() == .alertSecondButtonReturn, indexForChange(change) == current {
                    reloadDocument(nil)
                }
            }
        case .reloadClean:
            reloadNext(eligible[...], errors: [])
            return
        }
        finishChecking()
    }

    private func eligibleIndex(_ change: ExternalChange) -> Int? {
        guard change.observation.state == .modified, let index = indexForChange(change),
              !documents[index].dirty, !editors[index].hasMarkedText() else { return nil }
        return index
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
                    (eligibleIndex(change) == nil ? "已修改，保留本地编辑" : "已修改")
                return "【\(label)】\(change.url.path)"
            }.joined(separator: "\n")
        }
        alert.accessoryView = list
        alert.addButton(withTitle: "全部保留")
        let count = changes.filter { eligibleIndex($0) != nil }.count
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
    private func reloadNext(_ pending: ArraySlice<ExternalChange>, errors: [String]) {
        var rest = pending
        while let change = rest.popFirst() {
            guard let index = eligibleIndex(change) else { continue }
            let doc = documents[index], format = doc.format, expected = doc.diskTargetURL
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
                    if let index = self.eligibleIndex(change), self.documents[index].format == format,
                       self.documents[index].diskTargetURL == expected {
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
