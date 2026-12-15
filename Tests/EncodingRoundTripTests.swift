import AppKit

@main struct EncodingRoundTripTests {
    static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = App()
        app.sessionDirectoryOverride = root
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 350),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        var warnings = 0
        app.confirmAmbiguousEncoding = { _ in warnings += 1; return true }
        let content = "中文🙂\r\nSELECT 1\nA\rB"
        for format in TextFileCodec.Format.allCases {
            let url = root.appendingPathComponent(format.rawValue + ".sql")
            let original = TextFileCodec.encode(content, format: format)!
            if format == .utf16LEPlain || format == .utf16BEPlain {
                let independent = content.data(using: format == .utf16LEPlain ? .utf16LittleEndian : .utf16BigEndian)!
                precondition(original == independent)
            }
            try original.write(to: url)
            app.openFiles([url])
            let index = app.current, editor = app.editors[index], doc = app.documents[index]
            if format == .utf16LEPlain || format == .utf16BEPlain {
                precondition(doc.encodingWarning != nil)
            }
            precondition(doc.format == format && editor.string.utf8.elementsEqual(content.utf8))
            precondition(app.save(index, forcePanel: false))
            let untouched = try Data(contentsOf: url)
            precondition(untouched == original && warnings == 0)
            for (tag, ending) in LineEnding.allCases.enumerated() {
                let item = NSMenuItem(); item.tag = tag
                app.convertLineEndings(item)
                precondition(app.save(index, forcePanel: false))
                let disk = try Data(contentsOf: url)
                let expected = ["中文🙂", "SELECT 1", "A", "B"].joined(separator: ending.separator)
                precondition(disk == TextFileCodec.encode(expected, format: format))
                try app.reloadFromDisk(index)
                precondition(editor.string.utf8.elementsEqual(expected.utf8))
            }
            warnings = 0
        }
        let chinese = root.appendingPathComponent("explicit.txt")
        let raw = Data([0x4E,0x2D,0x65,0x87])
        try raw.write(to: chinese)
        app.openFiles([chinese], preferred: .utf16BEPlain)
        precondition(app.editors[app.current].string == "中文")
        app.openFiles([chinese], preferred: .utf16LEPlain)
        precondition(app.editors[app.current].string == "中文")
        let sliced = Data([1, 0, 65, 0, 66, 0, 67, 0, 68]).dropFirst()
        precondition(TextFileCodec.decode(sliced)?.0 == "ABCD")
        for sample: [UInt8] in [[0,65,0,66], [0,65,0,66,0,67,0,68,0],
                                 [0,65,0,66,0,67,0,68,0,1], [65,0,66,0,67,0,68,0,0,0]] {
            let result = TextFileCodec.decode(Data(sample))?.1
            precondition(result != .utf16LEPlain && result != .utf16BEPlain)
        }
        let doubled = Data([0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF, 0x41])
        let doubledURL = root.appendingPathComponent("double-bom.txt")
        try doubled.write(to: doubledURL)
        app.openFiles([doubledURL])
        precondition(app.editors[app.current].string.utf8.elementsEqual("\u{feff}A".utf8))
        precondition(app.save(app.current, forcePanel: false))
        let roundTrip = try Data(contentsOf: doubledURL)
        precondition(roundTrip == doubled)
        // Foundation may silently discard a leading FEFF when encoding GB18030.
        // Reject that conversion, or require byte-exact text if a newer OS supports it.
        let leading = "\u{feff}中文"
        if let encoded = TextFileCodec.encode(leading, format: .gb18030) {
            precondition(TextFileCodec.decode(encoded, as: .gb18030)?.utf8.elementsEqual(leading.utf8) == true)
        }
        // C3 A9 is both UTF-8 é and a distinct valid Chinese GB18030 character.
        let ambiguous = Data([0xC3, 0xA9])
        let url = root.appendingPathComponent("ambiguous.txt")
        try ambiguous.write(to: url)
        app.openFiles([url])
        let i = app.current, editor = app.editors[i], doc = app.documents[i]
        precondition(editor.string == "é" && doc.encodingWarning != nil && app.status.stringValue.contains("核对编码"))
        editor.string = "edited"; doc.dirty = true
        app.confirmAmbiguousEncoding = { _ in warnings += 1; return false }
        precondition(!app.save(i, forcePanel: false))
        let preserved = try Data(contentsOf: url)
        precondition(warnings == 1 && preserved == ambiguous && doc.dirty && editor.string == "edited")
        app.confirmAmbiguousEncoding = { _ in warnings += 1; return true }
        precondition(app.save(i, forcePanel: false) && warnings == 2 && doc.encodingWarning == nil)
        let saved = try Data(contentsOf: url)
        precondition(saved == Data("edited".utf8))
        try ambiguous.write(to: url)
        try app.reloadFromDisk(i)
        precondition(doc.encodingWarning != nil)
        let choice = NSMenuItem()
        choice.tag = TextFileCodec.Format.allCases.firstIndex(of: .gb18030)!
        app.reopenEncoding(choice)
        precondition(doc.format == .gb18030 && editor.string != "é" && doc.encodingWarning == nil)
        precondition(app.save(i, forcePanel: false) && warnings == 2)
        let reinterpreted = try Data(contentsOf: url)
        precondition(reinterpreted == ambiguous)
        for bytes: [UInt8] in [[0xFF,0xFE,0x41], [0xFE,0xFF,0xD8,0], [0xFF,0xFE,0,0xDC], [0xEF,0xBB,0xBF,0xFF], [0x81]] {
            precondition(TextFileCodec.decode(Data(bytes)) == nil, "Accepted malformed input: " + String(describing: bytes))
        }
        precondition(TextFileCodec.warning(for: Data([65,0,66,0]), format: .utf8) != nil)
        precondition(TextFileCodec.warning(for: Data("ASCII".utf8), format: .utf8) == nil)
    }
}
