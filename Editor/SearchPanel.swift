import AppKit

final class SearchPanel: NSObject, NSWindowDelegate {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 364), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
    private let query = NSComboBox()
    private var history: SearchHistory!
    private let replacement = NSComboBox()
    private let regex = NSButton(checkboxWithTitle: "正则表达式", target: nil, action: nil)
    private let caseSensitive = NSButton(checkboxWithTitle: "区分大小写", target: nil, action: nil)
    private let wholeWord = NSButton(checkboxWithTitle: "全词匹配", target: nil, action: nil)
    private let message = NSTextField(labelWithString: "")
    private let acrossWorker = LatestWorkQueue()
    private var acrossCancellation: SearchCancellation?
    private var acrossGeneration = 0
    private var localSearchRunning = false
    private weak var indexedEditor: NSTextView?
    private var cached: (revision: Int, term: String, settings: SearchOptions, index: SearchEngine.Navigation)?
    private lazy var cancelSearch = NSButton(title: "取消跨标签搜索", target: self, action: #selector(cancelAcross(_:)))
    private var lastZero: NSRange?
    private var lastQuery = ""
    private var lastOptions: SearchOptions?
    private weak var lastEditor: NSTextView?
    var markLines: (NSTextView, Set<Int>) -> Void = { _, _ in }
    var allEditors: () -> [NSTextView] = { [] }
    var selectEditor: (NSTextView) -> Void = { _ in }
    var editor: () -> NSTextView?
    var openDocuments: () -> [BufferSearch.Document] = { [] }
    var currentDocumentID: () -> UUID? = { nil }
    var openResult: (BufferSearch.Hit, SearchCancellation, @escaping (Bool) -> Void) -> Void = { _, _, done in done(false) }
    private var bufferResults: BufferSearchResultsPanel?
    var replacementDocuments: () -> [BufferReplacement.Document] = { [] }
    var applyReplacements: (BufferReplacement.Plan) -> BufferReplacement.ApplyResult = { _ in .stale }
    var confirmReplacements: ((BufferReplacement.Plan) -> Bool)?

    init(defaults: UserDefaults? = nil, editor: @escaping () -> NSTextView?) {
        self.editor = editor
        super.init()
        history = SearchHistory(defaults: defaults, prefix: "editorSearch", fields: [query, replacement],
            options: ["regex": regex, "case": caseSensitive, "whole": wholeWord])
        panel.title = "查找与替换"; panel.isReleasedWhenClosed = false; panel.delegate = self
        let stack = NSStackView(); stack.orientation = .vertical; stack.spacing = 10; stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16); stack.alignment = .leading
        func row(_ title: String, _ field: NSTextField) -> NSStackView {
            let label = NSTextField(labelWithString: title); label.widthAnchor.constraint(equalToConstant: 48).isActive = true
            field.widthAnchor.constraint(equalToConstant: 400).isActive = true
            return NSStackView(views: [label, field])
        }
        stack.addArrangedSubview(row("查找：", query)); stack.addArrangedSubview(row("替换：", replacement))
        stack.addArrangedSubview(NSStackView(views: [regex, caseSensitive, wholeWord]))
        stack.addArrangedSubview(history.controls())
        let actions: [(String, Selector)] = [("上一个", #selector(previous(_:))), ("下一个", #selector(next(_:))), ("替换", #selector(replace(_:))), ("全部替换", #selector(replaceAll(_:))), ("匹配行加书签", #selector(markMatchingLines(_:)))]
        let buttons = NSStackView(); buttons.spacing = 6
        for (title, action) in actions { buttons.addArrangedSubview(NSButton(title: title, target: self, action: action)) }
        stack.addArrangedSubview(NSStackView(views: [
            NSButton(title: "跨标签上一个", target: self, action: #selector(previousAcross(_:))),
            NSButton(title: "跨标签下一个", target: self, action: #selector(nextAcross(_:))),
            cancelSearch
        ]))
        stack.addArrangedSubview(NSStackView(views: [
            NSButton(title: "在所有打开文档中全部替换…", target: self, action: #selector(replaceAllOpen(_:))),
            NSButton(title: "取消替换准备", target: self, action: #selector(cancelOpenReplacement(_:)))
        ]))
        stack.addArrangedSubview(NSStackView(views: [
            NSButton(title: "在当前文档中查找全部", target: self, action: #selector(findAllCurrent(_:))),
            NSButton(title: "在所有打开文档中查找全部", target: self, action: #selector(findAllOpen(_:)))
        ]))
        stack.addArrangedSubview(buttons); message.textColor = .secondaryLabelColor; stack.addArrangedSubview(message)
        panel.contentView = stack
    }
    func show() { panel.center(); panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(query) }
    private var options: SearchOptions { SearchOptions(regex: regex.state == .on, caseSensitive: caseSensitive.state == .on, wholeWord: wholeWord.state == .on) }
    @objc private func cancelOpenReplacement(_ sender: Any?) {
        invalidateAcross(); message.stringValue = "跨文档替换准备已取消"
    }
    @objc private func replaceAllOpen(_ sender: Any?) {
        invalidateAcross()
        history.record(includeSecond: true)
        let documents = replacementDocuments(), term = query.stringValue, value = replacement.stringValue, settings = options
        let cancellation = SearchCancellation(); acrossCancellation = cancellation
        let run = acrossGeneration
        message.stringValue = "正在准备跨文档替换…"
        acrossWorker.submit(after: 0) { [weak self] in
            let result = Result { try BufferReplacement.prepare(documents, query: term, replacement: value, options: settings, cancellation: cancellation) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.acrossGeneration == run else { return }
                guard self.query.stringValue == term, self.replacement.stringValue == value,
                      self.options.regex == settings.regex, self.options.caseSensitive == settings.caseSensitive,
                      self.options.wholeWord == settings.wholeWord else { self.message.stringValue = "替换条件已改变，请重新准备"; return }
                switch result {
                case .failure(let error): self.message.stringValue = error.localizedDescription
                case .success(let plan):
                    guard BufferReplacement.isCurrent(plan, documents: self.replacementDocuments()) else { self.message.stringValue = "文档或只读状态已改变，未应用替换"; return }
                    guard !plan.edits.isEmpty else { self.message.stringValue = "没有需要修改的匹配项；跳过 \(plan.skippedReadOnly) 个只读标签"; return }
                    let accepted: Bool
                    if let confirm = self.confirmReplacements { accepted = confirm(plan) }
                    else {
                        let alert = NSAlert(); alert.messageText = "在所有打开文档中全部替换？"
                        alert.informativeText = "将修改 \(plan.edits.count) 个文档中的 \(plan.count) 处匹配，跳过 \(plan.skippedReadOnly) 个只读标签。\n更改留在编辑器中，不会自动保存到磁盘。可在每个标签中分别撤销。"
                        alert.addButton(withTitle: "替换"); alert.addButton(withTitle: "取消")
                        accepted = alert.runModal() == .alertFirstButtonReturn
                    }
                    guard accepted, self.acrossGeneration == run, !cancellation.isCancelled else { self.message.stringValue = "替换已取消，未更改任何文档"; return }
                    switch self.applyReplacements(plan) {
                    case .applied: self.lastZero = nil; self.message.stringValue = "已在 \(plan.edits.count) 个文档替换 \(plan.count) 处；跳过 \(plan.skippedReadOnly) 个只读标签"
                    case .stale: self.message.stringValue = "文档或只读状态已改变，未应用替换"
                    case .refused(let count): self.message.stringValue = "编辑器拒绝继续替换；已修改 \(count) 个文档，可逐个撤销"
                    }
                }
            }
        }
    }
    @objc private func findAllOpen(_ sender: Any?) {
        showBufferResults(onlyDocument: nil)
    }
    @objc private func findAllCurrent(_ sender: Any?) {
        guard let id = currentDocumentID() else { return }
        showBufferResults(onlyDocument: id)
    }
    private func showBufferResults(onlyDocument: UUID?) {
        invalidateAcross()
        history.record()
        if bufferResults == nil {
            bufferResults = BufferSearchResultsPanel(documents: { [weak self] in self?.openDocuments() ?? [] }, navigate: { [weak self] hit, cancellation, done in
                guard let self else { done(false); return }; self.openResult(hit, cancellation, done)
            })
        }
        bufferResults?.search(query: query.stringValue, options: options, onlyDocument: onlyDocument)
    }
    private func report(_ error: Error) { message.stringValue = "查找失败：\(error.localizedDescription)" }
    private func runCurrent<T>(_ view: NSTextView, work: @escaping (String, SearchCancellation) throws -> T,
                               apply: @escaping (T) -> Void) {
        let snapshot = view.string
        guard (view.textStorage?.length ?? 0) >= 100_000 else {
            do { apply(try work(snapshot, SearchCancellation())) } catch { report(error) }
            return
        }
        let revision = (view as? SQLTextView)?.multiRevision?()
        let selection = view.editingSelectionSnapshot, term = query.stringValue, settings = options
        let run = acrossGeneration, token = SearchCancellation()
        acrossCancellation = token
        localSearchRunning = true
        cancelSearch.title = "取消当前搜索"
        message.stringValue = "正在搜索当前文档…"
        acrossWorker.submit(after: 0) { [weak self, weak view] in
            let result = Result { try work(snapshot, token) }
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, self.acrossGeneration == run, !token.isCancelled else { return }
                self.localSearchRunning = false
                self.cancelSearch.title = "取消跨标签搜索"
                guard let view, self.editor() === view, view.editingSelectionSnapshot == selection,
                      self.query.stringValue.utf16.elementsEqual(term.utf16), self.options == settings,
                      revision.map({ (view as? SQLTextView)?.multiRevision?() == $0 }) ?? view.string.utf16.elementsEqual(snapshot.utf16) else {
                    self.message.stringValue = "文档、选区或查找条件已改变，请重新查找"
                    return
                }
                switch result {
                case .success(let value): apply(value)
                case .failure(let error): self.report(error)
                }
            }
        }
    }

    private func find(backwards: Bool) {
        invalidateAcross()
        history.record()
        guard let view = editor() else { return }
        let term = query.stringValue, settings = options, selection = view.selectedRange()
        let revision = (view as? SQLTextView)?.multiRevision?()
        let zero = lastEditor === view && lastOptions == settings && lastQuery.utf16.elementsEqual(term.utf16) && selection == lastZero ? lastZero : nil
        func show(_ index: SearchEngine.Navigation) {
            guard let range = index.next(selection: selection, backwards: backwards, lastZero: zero) else {
                message.stringValue = "没有找到匹配项"; lastZero = nil; return
            }
            view.setSelectedRange(range)
            view.scrollRangeToVisible(range)
            lastZero = range.length == 0 ? range : nil
            lastOptions = settings
            lastQuery = term
            lastEditor = view
            message.stringValue = "找到 \(index.count) 处匹配"
        }
        if indexedEditor === view, let cached, cached.revision == revision,
           cached.term.utf16.elementsEqual(term.utf16), cached.settings == settings {
            show(cached.index)
            return
        }
        cached = nil
        runCurrent(view, work: { text, token in
            try SearchEngine.navigation(text, query: term, options: settings, selection: selection,
                                        lastZero: zero, cancellation: token)
        }, apply: { [weak self] index in
            if let revision, index.reusable {
                self?.indexedEditor = view
                self?.cached = (revision, term, settings, index)
            }
            show(index)
        })
    }
    @objc private func markMatchingLines(_ sender: Any?) {
        invalidateAcross()
        history.record()
        guard let active = editor() else { return }
        let text = active.string, queryText = query.stringValue, searchOptions = options
        let cancellation = SearchCancellation()
        acrossCancellation = cancellation
        let generation = acrossGeneration
        message.stringValue = "正在标记匹配行…"
        acrossWorker.submit(after: 0) { [weak self] in
            let result = Result { try Bookmarks.matchingLines(in: text, query: queryText, options: searchOptions, cancellation: cancellation) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.acrossGeneration == generation else { return }
                guard self.editor() === active, active.string == text, self.query.stringValue == queryText,
                      self.options.regex == searchOptions.regex,
                      self.options.caseSensitive == searchOptions.caseSensitive,
                      self.options.wholeWord == searchOptions.wholeWord else {
                    self.message.stringValue = "文档或查找条件已改变，请重新查找"
                    return
                }
                switch result {
                case .failure(let error): self.report(error)
                case .success(let lines):
                    self.markLines(active, lines)
                    self.message.stringValue = "已为 \(lines.count) 个匹配行添加书签"
                }
            }
        }
    }
    @objc private func nextAcross(_ sender: Any?) { findAcross(backwards: false) }
    @objc private func previousAcross(_ sender: Any?) { findAcross(backwards: true) }
    private func invalidateAcross() {
        localSearchRunning = false
        cancelSearch.title = "取消跨标签搜索"
        acrossCancellation?.cancel()
        acrossGeneration += 1
        acrossWorker.invalidate()
    }
    @objc private func cancelAcross(_ sender: Any?) {
        let local = localSearchRunning
        invalidateAcross()
        message.stringValue = local ? "当前搜索已取消" : "跨标签搜索已取消"
    }
    func windowWillClose(_ notification: Notification) { invalidateAcross(); cached = nil }
    private func findAcross(backwards: Bool) {
        invalidateAcross()
        history.record()
        let editors = allEditors()
        guard let active = editor(), let current = editors.firstIndex(where: { $0 === active }) else { return }
        let texts = editors.map(\.string)
        let queryText = query.stringValue, searchOptions = options
        let selection = active.selectedRange()
        let selectionSnapshot = active.editingSelectionSnapshot
        let previousZero = lastEditor === active && lastOptions == searchOptions && lastQuery.utf16.elementsEqual(queryText.utf16) && selection == lastZero ? lastZero : nil
        let cancellation = SearchCancellation()
        acrossCancellation = cancellation
        let generation = acrossGeneration
        message.stringValue = "正在搜索所有打开文档…"
        acrossWorker.submit(after: 0) { [weak self] in
            let result = Result { try OpenDocumentSearch.scan(texts, query: queryText, options: searchOptions, current: current, selection: selection, backwards: backwards, lastZero: previousZero, cancellation: cancellation) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.acrossGeneration == generation else { return }
                let currentEditors = self.allEditors()
                let unchanged = currentEditors.count == editors.count && zip(currentEditors, editors).allSatisfy { $0 === $1 }
                guard unchanged, zip(currentEditors, texts).allSatisfy({ $0.string == $1 }),
                      self.editor() === active, active.selectedRange() == selection, active.editingSelectionSnapshot == selectionSnapshot,
                      self.query.stringValue == queryText,
                      self.options.regex == searchOptions.regex,
                      self.options.caseSensitive == searchOptions.caseSensitive,
                      self.options.wholeWord == searchOptions.wholeWord else {
                    self.message.stringValue = "文档或查找条件已改变，请重新查找"
                    return
                }
                switch result {
                case .failure(let error): self.report(error)
                case .success(let scan):
                    let matches = scan.matches
                    guard let hit = OpenDocumentSearch.next(matches, current: current, selection: selection, backwards: backwards, lastZero: previousZero) else {
                        self.message.stringValue = "所有打开文档中没有匹配项"
                        return
                    }
                    let target = editors[hit.document]
                    self.selectEditor(target)
                    target.setSelectedRange(hit.range)
                    target.scrollRangeToVisible(hit.range)
                    self.lastZero = hit.range.length == 0 ? hit.range : nil
                    self.lastEditor = target
                    self.lastOptions = searchOptions
                    self.lastQuery = queryText
                    self.message.stringValue = "共 \(scan.total) 处匹配，位于第 \(hit.document + 1) 个标签"
                }
            }
        }
    }
    @objc private func next(_ sender: Any?) { find(backwards: false) }
    @objc private func previous(_ sender: Any?) { find(backwards: true) }
    @objc private func replace(_ sender: Any?) {
        invalidateAcross()
        history.record(includeSecond: true)
        guard let editor = editor() else { return }
        guard (editor as? SQLTextView)?.multipleSelections == nil else { message.stringValue = "多选区请直接输入替换，或使用全部替换"; return }
        let term = query.stringValue, settings = options, range = editor.selectedRange(), replacementText = replacement.stringValue
        runCurrent(editor, work: { text, token -> String? in
            let expression = try SearchEngine.expression(term, options: settings)
            let template = settings.regex ? replacementText : NSRegularExpression.escapedTemplate(for: replacementText)
            var value: String?
            expression.enumerateMatches(in: text, options: .reportProgress, range: NSRange(location: 0, length: text.utf16.count)) { match, _, stop in
                if token.isCancelled { stop.pointee = true; return }
                guard let match, match.range.location >= range.location else { return }
                stop.pointee = true
                if match.range == range { value = expression.replacementString(for: match, in: text, offset: 0, template: template) }
            }
            return value
        }, apply: { [weak self] value in
            guard let self else { return }
            guard self.replacement.stringValue.utf16.elementsEqual(replacementText.utf16) else {
                self.message.stringValue = "替换内容已改变，请重新替换"; return
            }
            guard let value else { self.find(backwards: false); return }
            guard editor.isEditable, editor.shouldChangeText(in: range, replacementString: value) else {
                self.message.stringValue = "当前文档无法编辑"; return
            }
            editor.textStorage?.replaceCharacters(in: range, with: value)
            editor.didChangeText()
            editor.setSelectedRange(NSRange(location: range.location + value.utf16.count, length: 0))
            self.lastZero = nil
            self.message.stringValue = "已替换 1 处"
        })
    }
    @objc private func replaceAll(_ sender: Any?) {
        invalidateAcross()
        history.record(includeSecond: true)
        guard let editor = editor() else { return }
        guard editor.isEditable else { message.stringValue = "当前文档无法编辑"; return }
        let term = query.stringValue, settings = options, value = replacement.stringValue
        runCurrent(editor, work: { text, token in
            let document = BufferReplacement.Document(id: UUID(), text: text, editable: true)
            return try BufferReplacement.prepare([document], query: term, replacement: value,
                                                 options: settings, cancellation: token).edits.first
        }, apply: { [weak self] edit in
            guard let self else { return }
            guard self.replacement.stringValue.utf16.elementsEqual(value.utf16) else {
                self.message.stringValue = "替换内容已改变，请重新替换"; return
            }
            guard let edit else { self.message.stringValue = "没有需要修改的匹配项"; return }
            let range = NSRange(location: 0, length: edit.original.utf16.count)
            guard editor.isEditable, editor.shouldChangeText(in: range, replacementString: edit.replacement) else {
                self.message.stringValue = "当前文档无法编辑"; return
            }
            editor.textStorage?.replaceCharacters(in: range, with: edit.replacement)
            editor.didChangeText()
            self.lastZero = nil
            self.message.stringValue = "已替换 \(edit.count) 处"
        })
    }
}
