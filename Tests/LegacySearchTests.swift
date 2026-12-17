import AppKit

@main struct LegacySearchTests {
    static func wait(_ test: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !test() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(test())
    }
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let url = root.appendingPathComponent("legacy.sql")
        let bytes = Data([0x93,0xFA,0x96,0x7B,0x8C,0xEA,0x5C,0x7E,0x0D,0x0A,0x93,0xFA])
        try bytes.write(to: url)
        let source = "日本語\\~\r\n日"
        precondition(TextFileCodec.decode(bytes, as: .shiftJIS) == source)
        for format in [TextFileCodec.Format.shiftJIS, .big5, .korean] {
            precondition(TextFileCodec.read(Data([0x81]), preferred: format) == nil)
        }
        let app = App()
        app.sessionDirectoryOverride = root
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        app.makeMenu()
        let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "编码" }!
        for submenu in menu.items.compactMap(\.submenu) {
            for format in TextFileCodec.Format.allCases {
                let destination = format.menuGroup.map { submenu.item(withTitle: $0)!.submenu! } ?? submenu
                let item = destination.item(withTitle: TextFileCodec.label(format))!
                precondition(TextFileCodec.Format.allCases[item.tag] == format)
            }
        }
        let panel = FilesSearchPanel { app.openSearchHit($0) }
        panel.setDirectory(root)
        panel.show()
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        let views = descendants(NSApp.windows.first { $0.title == "在文件夹中查找" }!.contentView!)
        let choice = views.compactMap { $0 as? NSPopUpButton }.first { $0.identifier?.rawValue == "fileSearchEncoding" }!
        let table = views.compactMap { $0 as? NSTableView }.first!
        func press(_ title: String) {
            views.compactMap { $0 as? NSButton }.first { $0.title == title }!.performClick(nil)
        }
        choice.selectItem(withTitle: TextFileCodec.label(.shiftJIS))
        views.compactMap { $0 as? NSComboBox }.first!.stringValue = "日"
        press("查找全部")
        wait { table.numberOfRows == 2 }
        choice.selectItem(withTitle: "Windows-1252")
        views.compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == "resultQuery" }!.stringValue = "本語"
        press("结果内查找")
        wait { table.numberOfRows == 1 }
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        precondition(NSApp.sendAction(table.doubleAction!, to: table.target, from: table))
        wait { app.documents.count == 2 }
        let i = app.current, doc = app.documents[i], editor = app.editors[i]
        precondition(doc.format == .shiftJIS && editor.string == source && editor.selectedRange() == NSRange(location: 1, length: 2))
        precondition(app.save(i, forcePanel: false) && (try? Data(contentsOf: url)) == bytes)
        let item = menu.item(withTitle: "转换保存编码")!.submenu!.item(withTitle: "UTF-8")!
        app.convertEncoding(item)
        precondition(doc.dirty && doc.format == .utf8)
        precondition(app.save(i, forcePanel: false) && (try? Data(contentsOf: url)) == Data(source.utf8))
        withExtendedLifetime(panel) {}
    }
}
