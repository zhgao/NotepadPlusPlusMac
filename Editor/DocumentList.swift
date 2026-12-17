import AppKit

final class DocumentListTable: NSTableView {
    var context: ((Int) -> NSMenu?)?
    var closeRow: ((Int) -> Void)?
    var activate: (() -> Void)?
    private func index(_ event: NSEvent) -> Int {
        row(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseDown(with event: NSEvent) {
        let row = index(event)
        guard row >= 0 else { super.mouseDown(with: event); return }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        activate?()
    }
    override func menu(for event: NSEvent) -> NSMenu? { context?(index(event)) }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { closeRow?(index(event)) }
        else { super.otherMouseDown(with: event) }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { activate?() }
        else { super.keyDown(with: event) }
    }
}

final class DocumentList: NSViewController, NSTableViewDelegate, NSTableViewDataSource, NSSearchFieldDelegate {
    struct Entry: Equatable {
        let id: UUID
        let url: URL?
        let number: Int
        let dirty: Bool
        let readOnly: Bool
        var name: String { url?.lastPathComponent ?? "未命名 \(number)" }
        var path: String { url?.deletingLastPathComponent().path ?? "" }
        var suffix: String { url?.pathExtension ?? "" }
    }

    let table = DocumentListTable()
    let search = NSSearchField()
    private let count = NSTextField(labelWithString: "")
    private let defaults: UserDefaults
    private var entries = [Entry]()
    private(set) var rows = [Entry]()
    private var active: UUID?
    private var order: String?
    private var ascending = true
    var onActivate: ((UUID) -> Void)?
    var onClose: ((UUID) -> Void)?
    var onMenu: ((UUID) -> NSMenu?)?
    var onHide: (() -> Void)?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 6, bottom: 6, right: 6)
        let hide = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "隐藏文档列表") ?? NSImage(),
                            target: self, action: #selector(hidePanel))
        hide.isBordered = false
        let reset = NSButton(title: "标签顺序", target: self, action: #selector(resetOrder))
        reset.controlSize = .small
        let title = NSStackView(views: [NSTextField(labelWithString: "文档列表"), NSView(), reset, hide])
        search.placeholderString = "搜索文件名或路径"
        search.delegate = self
        search.target = self
        search.action = #selector(pick)
        let menu = NSMenu()
        for (key, width) in [("名称", 160.0), ("扩展名", 72.0), ("路径", 280.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key))
            column.title = key
            column.width = width
            column.minWidth = 56
            table.addTableColumn(column)
            if key != "名称" {
                column.isHidden = !defaults.bool(forKey: "documentList." + key)
                let item = menu.addItem(withTitle: key, action: #selector(toggleColumn(_:)), keyEquivalent: "")
                item.target = self
                item.state = column.isHidden ? .off : .on
            }
        }
        table.headerView?.menu = menu
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.usesAlternatingRowBackgroundColors = true
        table.delegate = self
        table.dataSource = self
        table.activate = { [weak self] in self?.pick() }
        table.context = { [weak self] row in
            guard let self, self.rows.indices.contains(row) else { return nil }
            return self.onMenu?(self.rows[row].id)
        }
        table.closeRow = { [weak self] row in
            guard let self, self.rows.indices.contains(row) else { return }
            self.onClose?(self.rows[row].id)
        }
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.documentView = table
        count.textColor = .secondaryLabelColor
        count.font = .systemFont(ofSize: 11)
        for child in [title, search, scroll, count] as [NSView] {
            stack.addArrangedSubview(child)
            child.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -12).isActive = true
        }
        view = stack
    }

    @objc private func hidePanel() { onHide?() }
    @objc private func resetOrder() { order = nil; rebuild() }
    @objc private func toggleColumn(_ item: NSMenuItem) {
        guard let column = table.tableColumns.first(where: { $0.identifier.rawValue == item.title }) else { return }
        column.isHidden.toggle()
        defaults.set(!column.isHidden, forKey: "documentList." + item.title)
        item.state = column.isHidden ? .off : .on
        if column.isHidden && order == item.title { order = nil }
        rebuild()
    }
    @objc private func pick() {
        guard rows.indices.contains(table.selectedRow) else { return }
        onActivate?(rows[table.selectedRow].id)
    }
    func controlTextDidChange(_ notification: Notification) { rebuild() }

    func update(_ newEntries: [Entry], current: UUID?) {
        guard entries != newEntries else {
            if active != current { select(current) }
            return
        }
        entries = newEntries
        active = current
        rebuild()
    }
    func select(_ id: UUID?) {
        active = id
        if let row = rows.firstIndex(where: { $0.id == id }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        } else { table.deselectAll(nil) }
    }
    private func displayName(_ entry: Entry) -> String {
        if !entry.suffix.isEmpty, table.tableColumns.contains(where: { $0.identifier.rawValue == "扩展名" && !$0.isHidden }) {
            return (entry.name as NSString).deletingPathExtension
        }
        return entry.name
    }
    private func value(_ entry: Entry, _ key: String) -> String {
        switch key {
        case "路径": return entry.path
        case "扩展名": return entry.suffix
        default: return displayName(entry)
        }
    }
    private func rebuild() {
        let term = search.stringValue
        rows = term.isEmpty ? entries : entries.filter { ($0.url?.path ?? $0.name).localizedCaseInsensitiveContains(term) }
        if let order {
            let keys = rows.map { ($0, value($0, order)) }
            rows = keys.sorted {
                let comparison = $0.1.localizedStandardCompare($1.1)
                if comparison == .orderedSame { return $0.0.number < $1.0.number }
                return comparison == (ascending ? .orderedAscending : .orderedDescending)
            }.map { $0.0 }
        }
        for column in table.tableColumns {
            let key = column.identifier.rawValue
            column.title = key + (key == order ? (ascending ? " ↑" : " ↓") : "")
        }
        count.stringValue = "显示 \(rows.count) / \(entries.count) 个文档"
        table.reloadData()
        select(active)
        if !term.isEmpty && !rows.isEmpty && table.selectedRow == -1 {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }
    func tableView(_ tableView: NSTableView, didClick column: NSTableColumn) {
        let key = column.identifier.rawValue
        ascending = order == key ? !ascending : true
        order = key
        rebuild()
    }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
        rows.indices.contains(row) ? rows[row].name : nil
    }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column, rows.indices.contains(row) else { return nil }
        let entry = rows[row], key = column.identifier.rawValue
        let field = table.makeView(withIdentifier: column.identifier, owner: self) as? NSTextField ?? NSTextField(labelWithString: "")
        field.identifier = column.identifier
        field.lineBreakMode = .byTruncatingMiddle
        let flags = (entry.dirty ? "● " : "") + (entry.readOnly ? "🔒 " : "")
        field.stringValue = (key == "名称" ? flags : "") + value(entry, key)
        field.toolTip = entry.url?.path ?? entry.name
        field.setAccessibilityLabel((entry.dirty ? "未保存 " : "") + (entry.readOnly ? "只读 " : "") + (entry.url?.path ?? entry.name))
        return field
    }
}

extension App {
    func installDocumentList(in split: NSSplitViewController) {
        let list = DocumentList(defaults: workspacePreferences)
        let item = NSSplitViewItem(viewController: list)
        item.minimumThickness = 205
        item.maximumThickness = 540
        item.preferredThicknessFraction = 0.24
        item.canCollapse = true
        split.addSplitViewItem(item)
        documentList = list
        documentListItem = item
        list.onActivate = { [weak self] id in self?.activateListedDocument(id) }
        list.onHide = { [weak self] in self?.setDocumentListVisible(false) }
        list.onClose = { [weak self] id in
            guard let self, let index = self.documents.firstIndex(where: { $0.id == id }) else { return }
            self.closeDocuments([index], confirming: self.confirm)
        }
        list.onMenu = { [weak self] id in self?.documentMenu(id) }
        item.isCollapsed = !workspacePreferences.bool(forKey: "documentListVisible")
        documentListObserver = item.observe(\.isCollapsed, options: [.new]) { [weak self] item, _ in
            self?.workspacePreferences.set(!item.isCollapsed, forKey: "documentListVisible")
            self?.refreshDocumentList()
        }
        refreshDocumentList()
    }
    @objc func toggleDocumentList(_ sender: Any?) {
        setDocumentListVisible(documentListItem?.isCollapsed ?? true)
    }
    func setDocumentListVisible(_ visible: Bool) {
        let replace = window?.contentView === tabs
        let body = makeWorkspaceBody()
        if replace { window?.contentView = body }
        documentListItem?.isCollapsed = !visible
        if visible { window?.makeFirstResponder(documentList?.search) }
        else if editors.indices.contains(current) { window?.makeFirstResponder(editors[current]) }
    }
    func refreshDocumentList() {
        guard documentListItem?.isCollapsed == false, let documentList else { return }
        _ = documentList.view
        let entries = zip(documents, editors).enumerated().map { index, pair in
            DocumentList.Entry(id: pair.0.id, url: pair.0.url, number: index + 1,
                               dirty: pair.0.dirty, readOnly: !pair.1.isEditable)
        }
        documentList.update(entries, current: documents.indices.contains(current) ? documents[current].id : nil)
    }
    @discardableResult private func activateListedDocument(_ id: UUID) -> Bool {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return false }
        tabs.selectTabViewItem(at: index)
        window.makeFirstResponder(editors[index])
        return true
    }
    func documentMenu(_ id: UUID) -> NSMenu? {
        guard activateListedDocument(id) else { return nil }
        let menu = NSMenu()
        for (tag, title) in ["保存", "只读编辑模式", "关闭", "关闭其他标签"].enumerated() {
            let item = menu.addItem(withTitle: title, action: #selector(performDocumentAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.representedObject = id
            if tag == 1 { item.state = editors[current].isEditable ? .off : .on }
        }
        return menu
    }
    @objc private func performDocumentAction(_ item: NSMenuItem) {
        guard let id = item.representedObject as? UUID, activateListedDocument(id) else { return }
        switch item.tag {
        case 0: saveDocument(nil)
        case 1: toggleReadOnly(nil)
        case 2: closeTab(nil)
        case 3: closeOtherTabs(nil)
        default: break
        }
    }
}
