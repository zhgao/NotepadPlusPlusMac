import AppKit

extension App {
    @objc func cutBookmarkedLines(_ sender: Any?) { applyBookmarkLineOperation(.cut) }
    @objc func removeBookmarkedLines(_ sender: Any?) { applyBookmarkLineOperation(.removeMarked) }
    @objc func removeUnbookmarkedLines(_ sender: Any?) { applyBookmarkLineOperation(.removeUnmarked) }
    @objc func pasteBookmarkedLines(_ sender: Any?) {
        guard let value = bookmarkPasteboard.string(forType: .string) else { status.stringValue = "剪贴板没有文本"; return }
        applyBookmarkLineOperation(.paste(value))
    }
    @objc func cancelBookmarkLineOperation(_ sender: Any?) {
        bookmarkLineGeneration += 1; bookmarkLineCancellation?.cancel(); bookmarkLineWorker.invalidate(); pendingBookmarkLineOperation = nil; updateStatus()
    }
    func applyBookmarkLineOperation(_ operation: BookmarkLineOperations.Operation) {
        cancelBookmarkLineOperation(nil)
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView, !operation.mutates || editor.isEditable else { return }
        let document = documents[current], text = editor.string, selections = editor.editingSelections, bookmarks = document.bookmarks.positions
        let revision = document.metricsGeneration, generation = bookmarkLineGeneration, board = bookmarkPasteboard, clipboardVersion = board.changeCount
        let token = SearchCancellation(); bookmarkLineCancellation = token
        // Capture the primary selection before dispatch; never access AppKit from the worker.
        let primary = editor.selectedRange()
        let prepare = { try BookmarkLineOperations.prepare(text, bookmarkedLines: Set(bookmarks.values), selection: primary, operation: operation, cancellation: token) }
        let apply: (Result<BookmarkLineOperations.Prepared, Error>) -> Void = { [weak self, weak editor, weak document] result in
            guard let self, self.bookmarkLineGeneration == generation, !token.isCancelled else { return }
            self.pendingBookmarkLineOperation = nil
            guard let editor, let document, self.editors.indices.contains(self.current), self.editors[self.current] === editor,
                  self.documents[self.current] === document, document.metricsGeneration == revision,
                  document.bookmarks.positions == bookmarks, editor.string.utf16.elementsEqual(text.utf16), editor.editingSelections == selections,
                  !operation.mutates || editor.isEditable else { self.updateStatus(); return }
            if operation.touchesClipboard && board.changeCount != clipboardVersion { self.status.stringValue = "剪贴板已改变，请重试书签行操作"; return }
            switch result {
            case .failure(let error): self.status.stringValue = error.localizedDescription
            case .success(let prepared):
                if let copied = prepared.copiedText {
                    board.clearContents()
                    guard board.setString(copied, forType: .string) else { self.status.stringValue = "无法写入剪贴板，原文已保留"; return }
                }
                if let plan = prepared.plan {
                    let removed = Set(bookmarks.compactMap { prepared.removedLines.contains($0.value) ? $0.key : nil })
                    var updates: [UUID: Int] = [:]
                    for (id, line) in bookmarks { if let mapped = prepared.bookmarkLineUpdates[line] { updates[id] = mapped } }
                    if !plan.changes.isEmpty || !removed.isEmpty || !updates.isEmpty {
                        _ = editor.applyMultiple(plan, beforeSelections: selections, removingBookmarks: removed, bookmarkUpdates: updates, actionName: operation.title)
                    }
                }
                self.updateStatus()
            }
        }
        if text.utf16.count <= 256_000 && bookmarks.count <= 1_000 { apply(Result { try prepare() }) }
        else {
            pendingBookmarkLineOperation = generation; status.stringValue = "正在处理书签行…"
            bookmarkLineWorker.submit(after: 0) { let result = Result { try prepare() }; DispatchQueue.main.async { apply(result) } }
        }
    }
    func makeBookmarkMenu() -> NSMenu {
        let menu = NSMenu(title: "书签")
        for (title, action) in [("切换书签", #selector(toggleBookmark(_:))), ("下一个书签", #selector(nextBookmark(_:))), ("上一个书签", #selector(previousBookmark(_:))), ("复制书签行", #selector(copyBookmarkedLines(_:))), ("剪切书签行", #selector(cutBookmarkedLines(_:))), ("粘贴到书签行", #selector(pasteBookmarkedLines(_:))), ("删除书签行", #selector(removeBookmarkedLines(_:))), ("删除非书签行", #selector(removeUnbookmarkedLines(_:))), ("反转书签", #selector(invertBookmarks(_:))), ("清除所有书签", #selector(clearBookmarks(_:))), ("取消书签行操作", #selector(cancelBookmarkLineOperation(_:)))] { menu.addItem(withTitle: title, action: action, keyEquivalent: "") }
        let f2 = String(UnicodeScalar(NSF2FunctionKey)!)
        for item in menu.items {
            if item.action == #selector(nextBookmark(_:)) { item.keyEquivalent = f2; item.keyEquivalentModifierMask = [] }
            if item.action == #selector(previousBookmark(_:)) { item.keyEquivalent = f2; item.keyEquivalentModifierMask = [.shift] }
            if item.action == #selector(toggleBookmark(_:)) { item.keyEquivalent = f2; item.keyEquivalentModifierMask = [.command] }
        }
        return menu
    }
}
