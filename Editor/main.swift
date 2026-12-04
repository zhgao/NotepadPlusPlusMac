import AppKit

final class LineRuler: NSRulerView {
    weak var editor: NSTextView?
    init(scrollView: NSScrollView, editor: NSTextView) {
        self.editor = editor
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        ruleThickness = 48
        clientView = editor
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSColor(calibratedWhite: 0.95, alpha: 1).setFill(); rect.fill()
        guard let editor, let layout = editor.layoutManager, let container = editor.textContainer else { return }
        let text = editor.string as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.darkGray]
        var index = 0, line = 1
        let offset = editor.textContainerOrigin.y - (scrollView?.contentView.bounds.origin.y ?? 0)
        while index < text.length {
            let glyph = layout.glyphIndexForCharacter(at: index)
            let y = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + offset
            if y > rect.maxY { break }
            if y + 20 >= rect.minY { let label = "\(line)" as NSString; let size = label.size(withAttributes: attrs); label.draw(at: NSPoint(x: ruleThickness - size.width - 7, y: y), withAttributes: attrs) }
            let range = text.lineRange(for: NSRange(location: index, length: 0)); index = NSMaxRange(range); line += 1
        }
        if text.length == 0 || text.substring(from: max(0, text.length - 1)) == "\n" {
            let y = layout.extraLineFragmentRect.minY + offset
            ("\(line)" as NSString).draw(at: NSPoint(x: ruleThickness - 15, y: y), withAttributes: attrs)
        }
        _ = container
        NSColor.separatorColor.setFill(); NSRect(x: ruleThickness - 1, y: rect.minY, width: 1, height: rect.height).fill()
    }
}

final class Document {
    var url: URL?
    var text = ""
    var encoding: String.Encoding = .utf8
    var dirty = false
    var title: String { (url?.lastPathComponent ?? "未命名") + (dirty ? " •" : "") }
}

final class App: NSObject, NSApplicationDelegate, NSTextViewDelegate, NSTabViewDelegate, NSWindowDelegate {
    var window: NSWindow!
    let tabs = NSTabView()
    var documents: [Document] = []
    var editors: [NSTextView] = []
    let status = NSTextField(labelWithString: "")
    var current: Int { guard let item = tabs.selectedTabViewItem else { return 0 }; return max(0, tabs.indexOfTabViewItem(item)) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Notepad++Mac"
        window.center()
        window.delegate = self
        let stack = NSStackView()
        stack.orientation = .vertical; stack.spacing = 0
        tabs.delegate = self
        makeMenu()
        let menuRow = NSStackView(); menuRow.orientation = .horizontal; menuRow.spacing = 0; menuRow.alignment = .centerY
        if let main = NSApp.mainMenu { for item in main.items.dropFirst() { guard let submenu = item.submenu else { continue }; let button = NSPopUpButton(frame: .zero, pullsDown: true); button.bezelStyle = .texturedRounded; let popup = NSMenu(); popup.addItem(withTitle: submenu.title, action: nil, keyEquivalent: ""); for child in submenu.items { popup.addItem(child.copy() as! NSMenuItem) }; button.menu = popup; menuRow.addArrangedSubview(button) } }
        let menuContainer = NSStackView(views: [menuRow, NSView()]); menuContainer.orientation = .horizontal; menuContainer.spacing = 0
        stack.addArrangedSubview(menuContainer)
        let toolbar = NSStackView(); toolbar.orientation = .horizontal; toolbar.spacing = 4; toolbar.edgeInsets = NSEdgeInsets(top: 4, left: 7, bottom: 4, right: 7)
        let tools: [(String, String, Selector)] = [("doc.badge.plus", "新建", #selector(newDocument(_:))), ("folder", "打开", #selector(openDocument(_:))), ("square.and.arrow.down", "保存", #selector(saveDocument(_:))), ("scissors", "剪切", #selector(NSText.cut(_:))), ("doc.on.doc", "复制", #selector(NSText.copy(_:))), ("clipboard", "粘贴", #selector(NSText.paste(_:))), ("arrow.uturn.backward", "撤销", Selector(("undo:"))), ("arrow.uturn.forward", "重做", Selector(("redo:"))), ("magnifyingglass", "查找", #selector(showFind(_:)))]
        for (symbol, title, action) in tools { let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(), target: nil, action: action); button.bezelStyle = .texturedRounded; button.toolTip = title; button.widthAnchor.constraint(equalToConstant: 30).isActive = true; toolbar.addArrangedSubview(button) }
        let toolbarContainer = NSStackView(views: [toolbar, NSView()]); toolbarContainer.orientation = .horizontal; toolbarContainer.spacing = 0
        stack.addArrangedSubview(toolbarContainer)
        stack.addArrangedSubview(tabs)
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        status.alignment = .left
        stack.addArrangedSubview(status)
        window.contentView = stack
        tabs.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        status.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16).isActive = true
        newDocument(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func showFind(_ sender: Any?) { editors[current].performFindPanelAction(NSMenuItem.withFindTag()) }
    func makeMenu() {
        let bar = NSMenu(); NSApp.mainMenu = bar
        let app = NSMenuItem(); bar.addItem(app); let appMenu = NSMenu(); app.submenu = appMenu
        appMenu.addItem(withTitle: "退出 Notepad++Mac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = NSMenuItem(); bar.addItem(file); let menu = NSMenu(title: "文件"); file.submenu = menu
        for (title, action, key) in [("新建", #selector(newDocument(_:)), "n"), ("打开…", #selector(openDocument(_:)), "o"), ("保存", #selector(saveDocument(_:)), "s"), ("另存为…", #selector(saveAs(_:)), "S"), ("关闭标签", #selector(closeTab(_:)), "w")] { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
        let edit = NSMenuItem(); bar.addItem(edit); let em = NSMenu(title: "编辑"); edit.submenu = em
        em.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        em.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        em.addItem(.separator())
        for (title, action, key) in [("剪切", #selector(NSText.cut(_:)), "x"), ("复制", #selector(NSText.copy(_:)), "c"), ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")] { em.addItem(withTitle: title, action: action, keyEquivalent: key) }
        let find = NSMenuItem(title: "查找与替换", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f"); find.tag = Int(NSFindPanelAction.showFindPanel.rawValue); em.addItem(find)
        let replace = NSMenuItem(title: "替换", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "h"); replace.tag = Int(NSFindPanelAction.showFindPanel.rawValue); em.addItem(replace)
    }
    @objc func newDocument(_ sender: Any?) {
        let doc = Document(); documents.append(doc)
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.autoresizingMask = [.width, .height]
        let editor = NSTextView(frame: scroll.bounds); editor.isRichText = false; editor.isAutomaticQuoteSubstitutionEnabled = false; editor.isAutomaticDashSubstitutionEnabled = false; editor.isAutomaticTextReplacementEnabled = false
        editor.font = .monospacedSystemFont(ofSize: 13, weight: .regular); editor.isVerticallyResizable = true; editor.isHorizontallyResizable = true; editor.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude); editor.textContainer?.widthTracksTextView = false
        editor.allowsUndo = true; editor.usesFindBar = true; editor.delegate = self; scroll.documentView = editor; editors.append(editor)
        scroll.verticalRulerView = LineRuler(scrollView: scroll, editor: editor); scroll.hasVerticalRuler = true; scroll.rulersVisible = true
        let item = NSTabViewItem(identifier: doc); item.label = doc.title; item.view = scroll; tabs.addTabViewItem(item); tabs.selectTabViewItem(item); window.makeFirstResponder(editor); updateStatus()
    }
    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do {
                let data = try Data(contentsOf: url)
                let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
                let hasUTF16BOM = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
                let candidates: [String.Encoding] = hasUTF16BOM ? [.utf16, .utf8, gb] : [.utf8, gb]
                guard let pair = candidates.compactMap({ enc in String(data: data, encoding: enc).map { ($0, enc) } }).first else { throw NSError(domain: "NoteMac", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法识别文件编码"]) }
                newDocument(nil); let doc = documents[current]; doc.url = url; doc.encoding = pair.1; doc.text = pair.0; editors[current].string = pair.0; refresh()
            } catch { NSAlert(error: error).runModal() }
        }
    }
    @objc func saveDocument(_ sender: Any?) { _ = save(current, forcePanel: false) }
    @objc func saveAs(_ sender: Any?) { _ = save(current, forcePanel: true) }
    func save(_ i: Int, forcePanel: Bool) -> Bool {
        let doc = documents[i]; var target = doc.url
        if target == nil || forcePanel { let panel = NSSavePanel(); panel.nameFieldStringValue = doc.url?.lastPathComponent ?? "未命名.txt"; guard panel.runModal() == .OK else { return false }; target = panel.url }
        guard let url = target else { return false }
        do { guard let data = editors[i].string.data(using: doc.encoding, allowLossyConversion: false) else { throw NSError(domain: "NoteMac", code: 2, userInfo: [NSLocalizedDescriptionKey: "当前编码无法保存部分字符，请使用其他编辑器转换为 UTF-8。"] ) }; try data.write(to: url, options: .atomic); doc.url = url; doc.dirty = false; refresh(); return true } catch { NSAlert(error: error).runModal(); return false }
    }
    func confirm(_ i: Int) -> Bool {
        guard documents[i].dirty else { return true }
        let a = NSAlert(); a.messageText = "保存对“\(documents[i].title)”的更改？"; a.addButton(withTitle: "保存"); a.addButton(withTitle: "取消"); a.addButton(withTitle: "不保存")
        switch a.runModal() { case .alertFirstButtonReturn: return save(i, forcePanel: false); case .alertThirdButtonReturn: return true; default: return false }
    }
    @objc func closeTab(_ sender: Any?) { let i = current; guard confirm(i) else { return }; tabs.removeTabViewItem(tabs.tabViewItem(at: i)); documents.remove(at: i); editors.remove(at: i); if documents.isEmpty { newDocument(nil) }; refresh() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { for i in documents.indices where !confirm(i) { return .terminateCancel }; return .terminateNow }
    func windowShouldClose(_ sender: NSWindow) -> Bool { NSApp.terminate(nil); return false }
    func textDidChange(_ notification: Notification) { guard let editor = notification.object as? NSTextView, let i = editors.firstIndex(of: editor) else { return }; documents[i].dirty = true; editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true; refresh() }
    func textViewDidChangeSelection(_ notification: Notification) { updateStatus() }
    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) { updateStatus() }
    func refresh() { for i in documents.indices { tabs.tabViewItem(at: i).label = documents[i].title }; updateStatus() }
    func updateStatus() { guard !documents.isEmpty, current < editors.count else { return }; let text = editors[current].string as NSString; let pos = min(editors[current].selectedRange().location, text.length); let prefix = text.substring(to: pos); let line = prefix.filter { $0 == "\n" }.count + 1; let col = (prefix.components(separatedBy: "\n").last ?? "").count + 1; let lines = editors[current].string.filter { $0 == "\n" }.count + 1; let eol = editors[current].string.contains("\r\n") ? "Windows (CR LF)" : "Unix (LF)"; status.stringValue = "  普通文本       |       长度：\(text.length)    行数：\(lines)       |       行：\(line)    列：\(col)    选中：\(editors[current].selectedRange().length)       |       \(eol)       |       \(documents[current].encoding == .utf8 ? "UTF-8" : documents[current].encoding == .utf16 ? "UTF-16" : "GB18030")       |       INS" }
}

extension NSMenuItem {
    static func withFindTag() -> NSMenuItem { let item = NSMenuItem(); item.tag = Int(NSFindPanelAction.showFindPanel.rawValue); return item }
}

let app = NSApplication.shared
let delegate = App(); app.delegate = delegate; app.setActivationPolicy(.regular); app.run()
