import AppKit

final class WorkspaceNode: NSObject {
    let id = UUID()
    let url: URL?
    var name: String
    var kind: WorkspaceDirectory.Kind?
    weak var parent: WorkspaceNode?
    var children: [WorkspaceNode]?
    var loading = false, generation = 0
    var error: String?
    let worker = LatestWorkQueue()
    var cancellation: SearchCancellation?
    lazy var placeholder = WorkspaceNode(url: nil, name: "展开以载入", kind: nil)
    init(url: URL?, name: String, kind: WorkspaceDirectory.Kind?, parent: WorkspaceNode? = nil) { self.url = url; self.name = name; self.kind = kind; self.parent = parent }
    var items: [WorkspaceNode] { guard let children, !children.isEmpty else { return [placeholder] }; return children }
    func cancel() { generation += 1; cancellation?.cancel(); worker.invalidate(); loading = false }
}

final class WorkspaceOutlineView: NSOutlineView {
    var activate: (() -> Void)?
    override func keyDown(with event: NSEvent) { if event.keyCode == 36 || event.keyCode == 76 { activate?() } else { super.keyDown(with: event) } }
    override func rightMouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0 { selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        else { deselectAll(nil) }
        super.rightMouseDown(with: event)
    }
}

final class WorkspaceSidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate, NSMenuItemValidation {
    let outline = WorkspaceOutlineView(), message = NSTextField(wrappingLabelWithString: "添加文件夹以浏览文件")
    let hidden = NSButton(checkboxWithTitle: "显示隐藏文件", target: nil, action: nil)
    let expandButton = NSButton(title: "展开全部", target: nil, action: nil)
    private final class Expansion {
        var queue: [WorkspaceNode]
        var index = 0, skipped = 0, batchCount = 0, entryCount = 0
        var paused = false
        var reading: WorkspaceNode?
        var waiting: WorkspaceNode?
        init(_ roots: [WorkspaceNode]) { queue = roots }
    }
    private var expansion: Expansion?
    private var collapsingAll = false
    var expanding: Bool { expansion?.paused == false }
    private let remove = NSButton(title: "移除", target: nil, action: nil)
    private(set) var roots: [WorkspaceNode] = []
    // Keep each root independent even when one root contains another.
    private var expanded: [String: Set<String>] = [:]
    var onExpansionChanged: ([String: [String]]) -> Void = { _ in }
    var onLayout: () -> Void = {}
    override func viewDidLayout() {
        super.viewDidLayout()
        if active && view.window != nil { onLayout() }
    }
    private func saveExpansion() { onExpansionChanged(expanded.mapValues { $0.sorted() }) }
    private func rootPath(_ node: WorkspaceNode) -> String? {
        var root = node
        while let parent = root.parent { root = parent }
        return root.url?.path
    }
    private func wantsExpansion(_ node: WorkspaceNode) -> Bool {
        guard node.kind == .folder, let path = node.url?.path, let root = rootPath(node) else { return false }
        return expanded[root]?.contains(path) == true
    }
    private var pendingLocate: URL?
    private(set) var active = false
    private let monitoring: Bool
    private lazy var watcher = WorkspaceDirectoryMonitor { [weak self] in DispatchQueue.main.async { [weak self] in self?.refresh(nil) } }
    var onOpen: ([URL]) -> Void = { _ in }
    var onFileCommand: ((WorkspaceSelection, String) throws -> Void)?
    var onAdd: () -> Void = {}
    var onHide: () -> Void = {}
    var onRootsChanged: ([URL]) -> Void = { _ in }
    var onHiddenChanged: (Bool) -> Void = { _ in }
    var currentFile: () -> URL? = { nil }
    init(monitoring: Bool = true) { self.monitoring = monitoring; super.init(nibName: nil, bundle: nil); _ = view }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func loadView() {
        let backdrop = NSVisualEffectView(); backdrop.material = .sidebar; backdrop.state = .followsWindowActiveState
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false; backdrop.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor), stack.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor), stack.topAnchor.constraint(equalTo: backdrop.topAnchor), stack.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)])
        let heading = NSTextField(labelWithString: "文件夹工作区"); heading.font = .boldSystemFont(ofSize: 12)
        let close = NSButton(title: "隐藏", target: self, action: #selector(hide(_:)))
        stack.addArrangedSubview(NSStackView(views: [heading, close]))
        remove.target = self; remove.action = #selector(removeRoot(_:)); remove.isEnabled = false
        stack.addArrangedSubview(NSStackView(views: [NSButton(title: "添加", target: self, action: #selector(add(_:))), remove, NSButton(title: "刷新", target: self, action: #selector(refresh(_:)))]))
        expandButton.target = self
        expandButton.action = #selector(toggleExpandAll(_:))
        stack.addArrangedSubview(NSStackView(views: [expandButton, NSButton(title: "收起全部", target: self, action: #selector(collapseAll(_:)))]))
        stack.addArrangedSubview(NSButton(title: "定位当前文件", target: self, action: #selector(locateCurrent(_:))))
        hidden.target = self; hidden.action = #selector(changeHidden(_:)); stack.addArrangedSubview(hidden)
        outline.identifier = NSUserInterfaceItemIdentifier("workspaceTree")
        let column = NSTableColumn(identifier: .init("workspaceName")); column.title = "文件"; column.width = 230
        outline.addTableColumn(column); outline.outlineTableColumn = column; outline.headerView = nil; outline.rowHeight = 22
        outline.indentationPerLevel = 14; outline.style = .sourceList; outline.backgroundColor = .clear
        outline.dataSource = self; outline.delegate = self; outline.target = self; outline.doubleAction = #selector(activateSelection(_:))
        outline.activate = { [weak self] in self?.activateSelection(nil) }
        outline.registerForDraggedTypes([.fileURL])
        let menu = NSMenu(); menu.delegate = self; outline.menu = menu
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.drawsBackground = false; scroll.documentView = outline
        stack.addArrangedSubview(scroll); scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
        message.font = .systemFont(ofSize: 11); message.maximumNumberOfLines = 3; stack.addArrangedSubview(message)
        message.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16).isActive = true
        view = backdrop
    }
    func setRoots(_ urls: [URL], expansion: [String: [String]] = [:]) {
        stopExpansion()
        for node in allNodes { node.cancel() }
        roots = WorkspaceDirectory.roots(urls).map { WorkspaceNode(url: $0, name: $0.lastPathComponent.isEmpty ? "/" : $0.lastPathComponent, kind: .folder) }
        expanded = [:]
        for path in roots.compactMap({ $0.url?.path }) {
            expanded[path] = Set(expansion[path] ?? [path])
        }
        pendingLocate = nil; outline.reloadData(); if active { restoreExpansion() }; updateWatching()
    }
    func addFolders(_ urls: [URL]) {
        stopExpansion()
        let existing = Set(roots.compactMap(\.url))
        var added: [WorkspaceNode] = []
        for url in WorkspaceDirectory.roots(urls) where !existing.contains(url) {
            let node = WorkspaceNode(url: url, name: url.lastPathComponent.isEmpty ? "/" : url.lastPathComponent, kind: .folder)
            roots.append(node); added.append(node); expanded[url.path] = [url.path]
        }
        outline.reloadData(); onRootsChanged(roots.compactMap(\.url)); saveExpansion()
        if active { restoreExpansion(); for root in added { load(root) } }
        updateWatching()
    }
    var allNodes: [WorkspaceNode] {
        var result: [WorkspaceNode] = [], pending = roots
        while let node = pending.popLast() { result.append(node); pending += node.children ?? [] }
        return result
    }
    func setActive(_ enabled: Bool) {
        active = enabled
        if !enabled { stopExpansion() }
        if enabled { restoreExpansion(); refresh(nil) } else { pendingLocate = nil; for node in allNodes { node.cancel() } }
        updateWatching()
    }
    func setShowHidden(_ enabled: Bool) { hidden.state = enabled ? .on : .off; if active { refresh(nil) } }
    private func updateWatching() {
        guard monitoring, !expanding, !collapsingAll else { return }
        var urls = roots.compactMap(\.url)
        if active {
            for row in 0..<outline.numberOfRows { if let node = outline.item(atRow: row) as? WorkspaceNode, node.kind == .folder, outline.isItemExpanded(node), let url = node.url { urls.append(url) } }
        }
        watcher.setDirectories(active ? urls : [])
    }
    private func load(_ node: WorkspaceNode, force: Bool = false, limit: Int? = nil) {
        guard active, node.kind == .folder, let url = node.url, force || (!node.loading && node.children == nil) else { return }
        node.cancel(); node.loading = true; node.error = nil; node.placeholder.name = "正在读取…"
        let run = node.generation, showHidden = hidden.state == .on, token = SearchCancellation(); node.cancellation = token
        message.stringValue = "正在读取 \(node.name)…"; outline.reloadItem(node, reloadChildren: true)
        node.worker.submit(after: 0) { [weak self, weak node] in
            let result = Result { try WorkspaceDirectory.children(at: url, showHidden: showHidden, cancellation: token, limit: limit) }
            DispatchQueue.main.async { [weak self, weak node] in
                guard let self, let node, self.active, node.generation == run, !token.isCancelled, let root = self.rootPath(node), self.expanded[root] != nil else { return }
                node.loading = false
                if let job = self.expansion, job.reading === node {
                    job.reading = nil
                    if case .failure = result {
                        node.placeholder.name = "展开以载入"
                        job.waiting = nil
                        job.skipped += 1
                        self.nextFolder(job)
                        return
                    }
                }
                switch result {
                case .failure(let error):
                    for child in node.children ?? [] { self.cancelTree(child) }
                    node.children = []; node.error = error.localizedDescription; node.placeholder.name = "无法读取：\(error.localizedDescription)"
                    self.message.stringValue = "无法读取 \(node.name)，可刷新重试"
                case .success(let entries):
                    let oldChildren = node.children ?? []
                    let existing = Dictionary(uniqueKeysWithValues: (node.children ?? []).compactMap { child in child.url.map { ($0, child) } })
                    node.children = entries.map { entry in
                        let child = existing[entry.url] ?? WorkspaceNode(url: entry.url, name: entry.name, kind: entry.kind, parent: node)
                        if child.kind != entry.kind { self.cancelTree(child); child.children = nil }
                        child.kind = entry.kind; child.name = entry.name; child.parent = node
                        return child
                    }
                    let retained = Set((node.children ?? []).map(\.id))
                    for old in oldChildren where !retained.contains(old.id) { self.cancelTree(old) }
                    node.placeholder.name = "（空文件夹）"; self.message.stringValue = "\(node.name)：\(entries.count) 项"
                }
                self.outline.reloadItem(node, reloadChildren: true)
                if let job = self.expansion, !job.paused {
                    if job.waiting === node {
                        job.waiting = nil
                        self.expandNext(job)
                    }
                } else {
                    self.restoreExpansion(); self.updateWatching(); self.advanceLocate()
                }
            }
        }
    }
    @objc func toggleExpandAll(_ sender: Any?) {
        guard active, !roots.isEmpty else { return }
        if expanding { stopExpansion(); return }
        pendingLocate = nil
        let job = expansion ?? Expansion(roots)
        expansion = job
        job.paused = false
        job.batchCount = 0
        job.entryCount = 0
        expandButton.title = "取消展开"
        expandNext(job)
    }

    private func stopExpansion() {
        guard let job = expansion else { return }
        expansion = nil
        if let node = job.reading {
            node.cancel()
            node.placeholder.name = "展开以载入"
        }
        expandButton.title = "展开全部"
        message.stringValue = "已取消展开"
        saveExpansion()
        updateWatching()
    }

    // Only start one directory read at a time. Yield to events even for cached folders.
    private func expandNext(_ job: Expansion) {
        guard expansion === job, !job.paused else { return }
        if job.index == job.queue.count {
            stopExpansion()
            message.stringValue = job.skipped == 0 ? "已展开全部 \(job.index) 个目录" :
                "跳过 \(job.skipped) 个过大或不可读目录，可单独展开"
            return
        }
        if job.batchCount >= 256 || job.entryCount >= 5000 {
            job.paused = true
            expandButton.title = "继续展开"
            message.stringValue = "已处理 \(job.index) 个目录，点击继续展开"
            saveExpansion()
            updateWatching()
            return
        }
        let node = job.queue[job.index]
        guard node.kind == .folder, outline.row(forItem: node) >= 0 else {
            job.skipped += 1
            nextFolder(job)
            return
        }
        if node.loading { job.waiting = node; return }
        if node.children == nil || node.error != nil {
            job.waiting = node
            job.reading = node
            load(node, force: true, limit: 2000)
            return
        }
        let children = node.children ?? []
        job.entryCount += children.count
        job.queue.append(contentsOf: children.filter { $0.kind == .folder })
        if !outline.isItemExpanded(node) { outline.expandItem(node) }
        nextFolder(job)
    }

    private func nextFolder(_ job: Expansion) {
        job.index += 1
        job.batchCount += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) { [weak self, weak job] in
            if let job { self?.expandNext(job) }
        }
    }

    private func restoreExpansion() {
        for node in allNodes where wantsExpansion(node) && outline.row(forItem: node) >= 0 && !outline.isItemExpanded(node) { outline.expandItem(node) }
    }
    @objc func refresh(_ sender: Any?) {
        stopExpansion()
        guard active else { return }
        let targets = allNodes.filter { node in node.parent == nil || (wantsExpansion(node) && outline.row(forItem: node) >= 0) }
        for node in targets where node.kind == .folder { load(node, force: true) }
    }
    @objc private func add(_ sender: Any?) { onAdd() }
    @objc private func hide(_ sender: Any?) { onHide() }
    @objc func changeHidden(_ sender: Any?) { onHiddenChanged(hidden.state == .on); refresh(nil) }
    @objc func collapseAll(_ sender: Any?) {
        collapsingAll = true
        stopExpansion()
        expanded = expanded.mapValues { _ in [] }
        saveExpansion()
        pendingLocate = nil
        outline.collapseItem(nil, collapseChildren: true)
        collapsingAll = false
        updateWatching()
    }
    private func cancelTree(_ node: WorkspaceNode) {
        var pending = [node]
        while let child = pending.popLast() { child.cancel(); pending += child.children ?? [] }
    }
    @objc func removeRoot(_ sender: Any?) {
        stopExpansion()
        guard let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode, node.parent == nil, roots.contains(where: { $0 === node }) else { return }
        cancelTree(node)
        if let path = node.url?.path { expanded.removeValue(forKey: path) }
        roots.removeAll { $0 === node }; pendingLocate = nil; outline.reloadData(); onRootsChanged(roots.compactMap(\.url)); saveExpansion(); updateWatching()
        message.stringValue = "已从工作区移除，磁盘文件未更改"
    }
    @objc func activateSelection(_ sender: Any?) {
        guard let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode, let url = node.url else { return }
        if node.kind == .folder {
            if outline.isItemExpanded(node) { outline.collapseItem(node) } else { outline.expandItem(node); load(node) }
        } else {
            var directory: ObjCBool = false
            if node.kind == .symbolicLink, FileManager.default.fileExists(atPath: url.path, isDirectory: &directory), directory.boolValue { message.stringValue = "目录符号链接暂不展开"; return }
            onOpen([url])
        }
    }
    @objc func locateCurrent(_ sender: Any?) { guard let url = currentFile() else { message.stringValue = "请先打开或保存一个文件"; return }; locate(url) }
    func locate(_ url: URL) { stopExpansion(); pendingLocate = url.standardizedFileURL; advanceLocate() }
    private func advanceLocate() {
        guard let target = pendingLocate else { return }
        let candidate = roots.sorted { ($0.url?.pathComponents.count ?? 0) > ($1.url?.pathComponents.count ?? 0) }.first { node in node.url.flatMap { WorkspaceDirectory.relativeComponents(of: target, in: $0) } != nil }
        guard var node = candidate, let root = node.url, let parts = WorkspaceDirectory.relativeComponents(of: target, in: root) else { pendingLocate = nil; message.stringValue = "当前文件不在工作区中"; return }
        for part in parts {
            if node.kind != .folder { pendingLocate = nil; message.stringValue = "路径经过未展开的符号链接"; return }
            outline.expandItem(node); if node.children == nil { load(node); return }; if node.loading { return }
            guard let next = node.children?.first(where: { $0.name == part }) else { pendingLocate = nil; message.stringValue = "文件未显示，可刷新或显示隐藏文件后重试"; return }
            node = next
        }
        let row = outline.row(forItem: node)
        if row >= 0 { outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false); outline.scrollRowToVisible(row); message.stringValue = "已定位：\(node.name)" }
        pendingLocate = nil
    }
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { guard let node = item as? WorkspaceNode else { return roots.count }; return node.kind == .folder ? node.items.count : 0 }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? WorkspaceNode)?.items[index] ?? roots[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? WorkspaceNode)?.kind == .folder }
    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { (item as? WorkspaceNode)?.url != nil }
    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? WorkspaceNode,
              let path = node.url?.path, let root = rootPath(node) else { return }
        if expanded[root]?.insert(path).inserted == true && !expanding { saveExpansion() }
        load(node)
        updateWatching()
    }
    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !collapsingAll else { return }
        stopExpansion()
        guard let node = notification.userInfo?["NSObject"] as? WorkspaceNode,
              let path = node.url?.path, let root = rootPath(node) else { return }
        if expanded[root]?.remove(path) != nil { saveExpansion() }
        updateWatching()
    }
    func outlineViewSelectionDidChange(_ notification: Notification) { let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode; remove.isEnabled = node?.url != nil && node?.parent == nil }
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? WorkspaceNode else { return nil }
        let id = NSUserInterfaceItemIdentifier("workspaceCell"), cell = outline.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? NSTableCellView()
        if cell.textField == nil {
            cell.identifier = id
            let image = NSImageView(), label = NSTextField(labelWithString: "")
            image.translatesAutoresizingMaskIntoConstraints = false; label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(image); cell.addSubview(label); cell.imageView = image; cell.textField = label
            NSLayoutConstraint.activate([image.leadingAnchor.constraint(equalTo: cell.leadingAnchor), image.widthAnchor.constraint(equalToConstant: 16), image.heightAnchor.constraint(equalToConstant: 16), image.centerYAnchor.constraint(equalTo: cell.centerYAnchor), label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 4), label.trailingAnchor.constraint(equalTo: cell.trailingAnchor), label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            label.lineBreakMode = .byTruncatingMiddle
        }
        cell.textField?.stringValue = node.name; cell.toolTip = node.url?.path ?? node.name
        cell.imageView?.image = node.kind.map { NSImage(systemSymbolName: $0 == .folder ? "folder" : ($0 == .symbolicLink ? "link" : "doc"), accessibilityDescription: nil) } ?? nil
        return cell
    }
    func didChangeWorkspace(_ selection: WorkspaceSelection, target: URL?) {
        stopExpansion()
        pendingLocate = nil
        if selection.folder && !selection.command.creates {
            let old = selection.source.path
            for root in Array(expanded.keys) {
                expanded[root] = Set((expanded[root] ?? []).compactMap { path in
                    guard path == old || path.hasPrefix(old + "/") else { return path }
                    return target.map { $0.path + String(path.dropFirst(old.count)) }
                })
            }
            saveExpansion()
        }
        let parent = selection.command.creates ? selection.node : selection.node.parent
        if let parent {
            outline.expandItem(parent)
            load(parent, force: true)
        }
        if let target { locate(target) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode
        if item.action == #selector(performWorkspaceCommand(_:)) {
            guard active, onFileCommand != nil, let node, item.representedObject as? WorkspaceNode === node,
                  let command = WorkspaceCommand(rawValue: item.title) else { return false }
            return command.accepts(node)
        }
        if item.action == #selector(removeRoot(_:)) { return node?.url != nil && node?.parent == nil }
        if item.action == #selector(activateSelection(_:)) { return node?.url != nil }
        return active
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let selected = outline.item(atRow: outline.selectedRow) as? WorkspaceNode
        func add(_ title: String, _ action: Selector) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = selected
            item.isEnabled = validateMenuItem(item)
        }
        add("打开或展开", #selector(activateSelection(_:)))
        if let selected, onFileCommand != nil {
            for command in WorkspaceCommand.allCases where command.accepts(selected) {
                add(command.rawValue, #selector(performWorkspaceCommand(_:)))
            }
        }
        menu.addItem(.separator())
        add(expandButton.title, #selector(toggleExpandAll(_:)))
        add("收起全部", #selector(collapseAll(_:)))
        add("刷新工作区", #selector(refresh(_:)))
        add("从工作区移除根目录", #selector(removeRoot(_:)))
    }
    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation { DocumentTabView.fileOperation(info) }
    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool { guard DocumentTabView.fileOperation(info) == .copy else { return false }; let urls = DocumentTabView.droppedFileURLs(from: info.draggingPasteboard); guard !urls.isEmpty else { return false }; onOpen(urls); return true }
}
