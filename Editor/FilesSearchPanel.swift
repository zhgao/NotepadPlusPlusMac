import AppKit

final class FilesSearchPanel: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 850, height: 645), styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
    private let path = NSTextField(labelWithString: "尚未选择文件夹")
    private let recent = NSPopUpButton(frame: .zero, pullsDown: true)
    private let query = NSComboBox()
    private var history: SearchHistory!
    private let filter = NSComboBox()
    private let encoding = NSPopUpButton(frame: .zero, pullsDown: false)
    private let regex = NSButton(checkboxWithTitle: "正则表达式", target: nil, action: nil)
    private let caseSensitive = NSButton(checkboxWithTitle: "区分大小写", target: nil, action: nil)
    private let wholeWord = NSButton(checkboxWithTitle: "全词匹配", target: nil, action: nil)
    private let recursive = NSButton(checkboxWithTitle: "包含子文件夹", target: nil, action: nil)
    private let hiddenFolders = NSButton(checkboxWithTitle: "包含隐藏文件夹", target: nil, action: nil)
    private let message = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private var directory: URL?
    private let refinement = ResultRefinement<FileSearchHit>()
    private var hits: [FileSearchHit] { refinement.hits }
    private var cancellation: SearchCancellation?
    private var generation = 0
    var openDocuments: () -> [URL: String] = { [:] }
    var onOpen: (FileSearchHit) -> Void

    init(defaults: UserDefaults? = nil, onOpen: @escaping (FileSearchHit) -> Void) {
        self.onOpen = onOpen; super.init()
        filter.stringValue = "*"
        recursive.state = .on
        history = SearchHistory(defaults: defaults, prefix: "folderSearch", fields: [query, filter],
            options: ["regex": regex, "case": caseSensitive, "whole": wholeWord,
                     "recursive": recursive, "hidden": hiddenFolders])
        panel.title = "在文件夹中查找"; panel.isReleasedWhenClosed = false; panel.delegate = self
        let stack = NSStackView(); stack.orientation = .vertical; stack.spacing = 8; stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        let choose = NSButton(title: "选择文件夹…", target: self, action: #selector(chooseFolder(_:)))
        path.lineBreakMode = .byTruncatingMiddle
        recent.identifier = NSUserInterfaceItemIdentifier("recentSearchDirectories")
        recent.widthAnchor.constraint(equalToConstant: 112).isActive = true
        history.directoriesChanged = { [weak self] in self?.refreshRecent() }
        refreshRecent()
        let folderRow = NSStackView(views: [choose, recent, path]); folderRow.orientation = .horizontal
        stack.addArrangedSubview(folderRow)
        let queryRow = NSStackView(views: [NSTextField(labelWithString: "查找："), query]); queryRow.orientation = .horizontal
        stack.addArrangedSubview(queryRow)
        filter.identifier = NSUserInterfaceItemIdentifier("fileNameFilter")
        filter.placeholderString = "例如：*.sql;!*.generated.sql"
        encoding.identifier = NSUserInterfaceItemIdentifier("fileSearchEncoding")
        encoding.addItem(withTitle: "自动识别")
        for format in TextFileCodec.Format.allCases { encoding.addItem(withTitle: TextFileCodec.label(format)) }
        encoding.toolTip = "按指定编码读取磁盘文件，已打开的文件使用编辑器内容"
        let filterRow = NSStackView(views: [NSTextField(labelWithString: "文件过滤："), filter,
                                           NSTextField(labelWithString: "编码："), encoding])
        filterRow.orientation = .horizontal
        stack.addArrangedSubview(filterRow)
        stack.addArrangedSubview(NSStackView(views: [regex, caseSensitive, wholeWord, recursive, hiddenFolders]))
        stack.addArrangedSubview(history.controls())
        stack.addArrangedSubview(NSStackView(views: [NSButton(title: "查找全部", target: self, action: #selector(search(_:))), NSButton(title: "取消搜索", target: self, action: #selector(cancel(_:)))]))
        for (name, width) in [("文件", 230.0), ("行", 55.0), ("内容", 430.0)] { let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(name)); col.title = name; col.width = width; table.addTableColumn(col) }
        table.delegate = self; table.dataSource = self; table.target = self; table.doubleAction = #selector(openSelected(_:))
        refinement.install(in: stack, table: table)
        refinement.makeLoader = { [weak self] in
            let buffers = self?.openDocuments() ?? [:]
            // The popup can change after a search. Keep the source encoding
            // attached to the hits, including subsequent searches within them.
            var formats: [URL: TextFileCodec.Format] = [:]
            for hit in self?.hits ?? [] { formats[hit.url] = hit.preferred }
            return { url in
                if let text = buffers[url.standardizedFileURL.resolvingSymlinksInPath()] { return text }
                guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                      info.isRegularFile == true, info.isSymbolicLink != true,
                      let size = info.fileSize, size <= 5_000_000,
                      let data = try? Data(contentsOf: url), data.count <= 5_000_000 else { return nil }
                return TextFileCodec.read(data, preferred: formats[url])?.0
            }
        }
        refinement.changed = { [weak self] in
            guard let self else { return }
            self.table.deselectAll(nil)
            self.table.reloadData()
        }
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.documentView = table
        stack.addArrangedSubview(scroll); stack.addArrangedSubview(message)
        panel.contentView = stack
        query.widthAnchor.constraint(greaterThanOrEqualToConstant: 420).isActive = true
        filter.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
    }
    func show() { panel.center(); panel.makeKeyAndOrderFront(nil) }
    func setDirectory(_ url: URL) { cancellation?.cancel(); generation += 1; refinement.reset([]); message.stringValue = ""; directory = url; path.stringValue = url.path }
    private func refreshRecent() {
        recent.removeAllItems()
        recent.addItem(withTitle: "最近目录")
        for directory in history.directories {
            let item = NSMenuItem(title: directory, action: #selector(useRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = directory
            recent.menu?.addItem(item)
        }
        recent.isEnabled = !history.directories.isEmpty
    }
    @objc private func useRecent(_ sender: NSMenuItem) {
        guard let directory = sender.representedObject as? String else { return }
        setDirectory(URL(fileURLWithPath: directory, isDirectory: true))
    }
    @objc private func chooseFolder(_ sender: Any?) {
        let picker = NSOpenPanel(); picker.canChooseFiles = false; picker.canChooseDirectories = true; picker.allowsMultipleSelection = false
        if picker.runModal() == .OK, let url = picker.url { setDirectory(url) }
    }
    @objc private func cancel(_ sender: Any?) { cancellation?.cancel() }
    @objc private func search(_ sender: Any?) {
        guard let directory else { message.stringValue = "请先选择文件夹"; return }
        let options = SearchOptions(regex: regex.state == .on, caseSensitive: caseSensitive.state == .on, wholeWord: wholeWord.state == .on)
        let includeHiddenFolders = hiddenFolders.state == .on
        let term = query.stringValue, includeSubfolders = recursive.state == .on, patterns = filter.stringValue
        do { _ = try SearchEngine.expression(term, options: options) } catch { message.stringValue = "查找失败：\(error.localizedDescription)"; return }
        history.record(includeSecond: true, directory: directory)
        cancellation?.cancel(); let token = SearchCancellation(); cancellation = token; generation += 1; let run = generation
        refinement.reset([]); message.stringValue = "正在搜索…"
        let buffers = openDocuments()
        let index = encoding.indexOfSelectedItem - 1
        let preferred = index >= 0 ? TextFileCodec.Format.allCases[index] : nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try FilesSearch.search(directory: directory, query: term, options: options, recursive: includeSubfolders, cancellation: token, fileFilter: patterns, includeHiddenFolders: includeHiddenFolders, openDocuments: buffers, preferred: preferred) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == run else { return }
                switch result {
                case .success(let report):
                    self.refinement.reset(report.hits)
                    self.message.stringValue = "\(report.cancelled ? "已取消；" : "")找到 \(report.hits.count) 处，扫描 \(report.scanned) 个文件，过滤 \(report.filtered) 个，跳过 \(report.skipped) 个\(report.truncated ? "；已达结果上限" : "")"
                case .failure(let error): self.message.stringValue = "搜索失败：\(error.localizedDescription)"
                }
            }
        }
    }
    func windowWillClose(_ notification: Notification) { refinement.cancel(); cancellation?.cancel(); generation += 1; message.stringValue = "搜索已取消" }
    func numberOfRows(in tableView: NSTableView) -> Int { hits.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard hits.indices.contains(row), let column else { return nil }
        let hit = hits[row], label = NSTextField(labelWithString: "")
        switch column.identifier.rawValue { case "文件": label.stringValue = hit.url.path; case "行": label.stringValue = "\(hit.line)"; default: label.stringValue = hit.preview }
        label.lineBreakMode = .byTruncatingMiddle; return label
    }
    @objc private func openSelected(_ sender: Any?) { let row = table.selectedRow; guard hits.indices.contains(row) else { return }; onOpen(hits[row]) }
}
