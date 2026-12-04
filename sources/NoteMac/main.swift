import AppKit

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
        stack.addArrangedSubview(tabs)
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        status.alignment = .right
        stack.addArrangedSubview(status)
        window.contentView = stack
        tabs.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        status.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16).isActive = true
        makeMenu(); newDocument(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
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
    func textDidChange(_ notification: Notification) { guard let editor = notification.object as? NSTextView, let i = editors.firstIndex(of: editor) else { return }; documents[i].dirty = true; refresh() }
    func textViewDidChangeSelection(_ notification: Notification) { updateStatus() }
    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) { updateStatus() }
    func refresh() { for i in documents.indices { tabs.tabViewItem(at: i).label = documents[i].title }; updateStatus() }
    func updateStatus() { guard !documents.isEmpty, current < editors.count else { return }; let text = editors[current].string as NSString; let pos = min(editors[current].selectedRange().location, text.length); let prefix = text.substring(to: pos); let line = prefix.filter { $0 == "\n" }.count + 1; let col = (prefix.components(separatedBy: "\n").last ?? "").count + 1; status.stringValue = "行 \(line)  列 \(col)     字符 \(text.length)     \(documents[current].encoding == .utf8 ? "UTF-8" : documents[current].encoding == .utf16 ? "UTF-16" : "GB18030")   " }
}

let app = NSApplication.shared
let delegate = App(); app.delegate = delegate; app.setActivationPolicy(.regular); app.run()
