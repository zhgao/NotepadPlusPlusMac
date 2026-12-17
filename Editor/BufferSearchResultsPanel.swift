import AppKit

final class BufferSearchResultsPanel: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 850, height: 550), styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
    private let heading = NSTextField(labelWithString: "")
    private let message = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private let worker = LatestWorkQueue()
    private var token: SearchCancellation?
    private var generation = 0
    private var navigationGeneration = 0
    private var navigationCancellation: SearchCancellation?
    private var searching = false
    private let refinement = ResultRefinement<BufferSearch.Hit>()
    private var hits: [BufferSearch.Hit] { refinement.hits }
    private var query = ""
    private var options = SearchOptions()
    private var onlyDocument: UUID?
    var documents: () -> [BufferSearch.Document]
    var navigate: (BufferSearch.Hit, SearchCancellation, @escaping (Bool) -> Void) -> Void
    init(documents: @escaping () -> [BufferSearch.Document], navigate: @escaping (BufferSearch.Hit, SearchCancellation, @escaping (Bool) -> Void) -> Void) {
        self.documents = documents; self.navigate = navigate
        super.init()
        panel.title = "查找结果（打开文档）"; panel.isReleasedWhenClosed = false; panel.delegate = self
        let stack = NSStackView(); stack.orientation = .vertical; stack.spacing = 8; stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        heading.lineBreakMode = .byTruncatingMiddle
        stack.addArrangedSubview(heading)
        let buttons = NSStackView()
        for (title, action) in [("重新搜索", #selector(repeatSearch(_:))), ("取消搜索", #selector(cancel(_:))), ("定位选中结果", #selector(openSelected(_:))), ("复制选中结果", #selector(copySelected(_:))), ("清空结果", #selector(clear(_:)))] {
            buttons.addArrangedSubview(NSButton(title: title, target: self, action: action))
        }
        stack.addArrangedSubview(buttons)
        for (title, width) in [("文档", 250.0), ("行", 60.0), ("内容", 450.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(title)); column.title = title; column.width = width; table.addTableColumn(column)
        }
        table.identifier = NSUserInterfaceItemIdentifier("bufferSearchResults")
        table.allowsMultipleSelection = true; table.delegate = self; table.dataSource = self; table.target = self; table.doubleAction = #selector(openSelected(_:))
        refinement.install(in: stack, table: table)
        refinement.makeLoader = { [weak self] in
            let snapshots = Dictionary(uniqueKeysWithValues: (self?.documents() ?? []).map { ($0.id, $0.text) })
            return { snapshots[$0] }
        }
        refinement.changed = { [weak self] in
            guard let self else { return }
            self.navigationCancellation?.cancel()
            self.navigationGeneration += 1
            self.table.deselectAll(nil)
            self.table.reloadData()
        }
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.documentView = table
        stack.addArrangedSubview(scroll); stack.addArrangedSubview(message); panel.contentView = stack
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
    }
    func search(query: String, options: SearchOptions, onlyDocument: UUID? = nil) {
        self.query = query; self.options = options; self.onlyDocument = onlyDocument
        panel.title = onlyDocument == nil ? "查找结果（打开文档）" : "查找结果（当前文档）"
        panel.center(); panel.makeKeyAndOrderFront(nil)
        beginSearch()
    }
    private func invalidate() { token?.cancel(); navigationCancellation?.cancel(); worker.invalidate(); generation += 1; navigationGeneration += 1; searching = false }
    private func beginSearch() {
        invalidate()
        let snapshots = documents().filter { onlyDocument == nil || $0.id == onlyDocument }, term = query, settings = options
        let cancellation = SearchCancellation(); token = cancellation
        let run = generation
        let modes = (settings.regex ? "正则" : "普通") + (settings.caseSensitive ? "，区分大小写" : "，忽略大小写") + (settings.wholeWord ? "，全词" : "")
        refinement.reset([]); heading.stringValue = "查找：\(term)（\(modes)）；搜索开始时的文档快照"
        searching = true
        message.stringValue = "正在搜索 \(snapshots.count) 个打开文档…"
        worker.submit(after: 0) { [weak self] in
            let result = Result { try BufferSearch.search(snapshots, query: term, options: settings, cancellation: cancellation) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == run else { return }
                self.searching = false
                switch result {
                case .failure(let error): self.message.stringValue = "查找失败：\(error.localizedDescription)"
                case .success(let report):
                    self.refinement.reset(report.hits)
                    self.message.stringValue = "\(report.cancelled ? "已取消；" : "")找到 \(report.hits.count) 处，涉及 \(report.matchingDocuments) 个文档，扫描 \(report.scanned) 个\(report.truncated ? "；已达结果上限" : "")"
                }
            }
        }
    }
    @objc private func repeatSearch(_ sender: Any?) { beginSearch() }
    @objc private func cancel(_ sender: Any?) { guard searching else { return }; token?.cancel(); message.stringValue = "正在取消搜索…" }
    @objc private func clear(_ sender: Any?) { invalidate(); refinement.reset([]); message.stringValue = "结果已清空" }
    @objc private func openSelected(_ sender: Any?) {
        guard hits.indices.contains(table.selectedRow) else { return }
        navigationCancellation?.cancel()
        let cancellation = SearchCancellation(); navigationCancellation = cancellation
        navigationGeneration += 1
        let run = navigationGeneration
        message.stringValue = "正在校验目标文档…"
        navigate(hits[table.selectedRow], cancellation) { [weak self] success in
            guard let self, self.navigationGeneration == run else { return }
            self.message.stringValue = success ? "已定位到匹配项" : "文档已关闭或内容已改变，请重新搜索"
        }
    }
    @objc private func copySelected(_ sender: Any?) {
        let value = table.selectedRowIndexes.compactMap { row -> String? in
            guard hits.indices.contains(row) else { return nil }
            let hit = hits[row]; return "\(hit.title)\t\(hit.line)\t\(hit.preview)"
        }.joined(separator: "\n")
        guard !value.isEmpty else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string)
    }
    func windowWillClose(_ notification: Notification) { refinement.cancel(); invalidate() }
    func numberOfRows(in tableView: NSTableView) -> Int { hits.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard hits.indices.contains(row), let column else { return nil }
        let hit = hits[row], label = NSTextField(labelWithString: "")
        switch column.identifier.rawValue { case "文档": label.stringValue = hit.title; case "行": label.stringValue = String(hit.line); default: label.stringValue = hit.preview }
        label.lineBreakMode = .byTruncatingMiddle; return label
    }
}
