import AppKit

@main struct HanEncodingTests {
    static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = App()
        app.sessionDirectoryOverride = root
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let be = Data([0x4E, 0x2D, 0x65, 0x87])
        let le = Data([0x2D, 0x4E, 0x87, 0x65])
        let url = root.appendingPathComponent("big.txt")
        try be.write(to: url)
        app.openFiles([url])
        let i = app.current, doc = app.documents[i], editor = app.editors[i]
        precondition(doc.format == .utf16BEPlain && editor.string == "中文" && doc.encodingWarning != nil)
        editor.string = "测试中文"
        doc.dirty = true
        app.confirmAmbiguousEncoding = { _ in false }
        precondition(!app.save(i, forcePanel: false))
        precondition((try? Data(contentsOf: url)) == be && doc.dirty && editor.string == "测试中文")
        app.confirmAmbiguousEncoding = { _ in true }
        precondition(app.save(i, forcePanel: false))
        precondition((try? Data(contentsOf: url)) == Data([0x6D,0x4B,0x8B,0xD5]) + be)
        try app.reloadFromDisk(i)
        precondition(editor.string == "测试中文" && doc.format == .utf16BEPlain)

        let second = root.appendingPathComponent("little.txt")
        try le.write(to: second)
        app.openFiles([second])
        let j = app.current
        precondition(app.documents[j].format == .gb18030)
        precondition(app.status.toolTip?.contains("UTF-16 LE") == true && app.status.toolTip?.contains("中文") == true)
        let choice = NSMenuItem()
        choice.tag = TextFileCodec.Format.allCases.firstIndex(of: .utf16LEPlain)!
        app.reopenEncoding(choice)
        precondition(app.editors[j].string == "中文" && !app.documents[j].dirty)
        app.editors[j].string = "中文。"
        app.documents[j].dirty = true
        precondition(app.save(j, forcePanel: false))
        precondition((try? Data(contentsOf: second)) == le + Data([0x02,0x30]))

        precondition(TextFileCodec.decode((Data([1]) + be).dropFirst())?.0 == "中文")
        precondition(TextFileCodec.decode(Data("中文".utf8))?.1 == .utf8)
        precondition(TextFileCodec.decode(Data([0xD6,0xD0,0xCE,0xC4]))?.1 == .gb18030)
        precondition(TextFileCodec.warning(for: Data("test".utf8), format: .utf8) == nil)
        precondition(TextFileCodec.warning(for: Data([0x87,0x65,0x87,0x65]), format: .gb18030) == nil)
        for bytes in [be + [0], Data([0,1]) + be, Data([0xD8,0]) + be,
                      Data(repeating: 0x4E, count: 8190) + Data([0x65,0x87,0,1,0x65,0x87])] {
            precondition(TextFileCodec.decode(bytes)?.1 != .utf16BEPlain)
        }
    }
}
