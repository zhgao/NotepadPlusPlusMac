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
        // Independent byte fixtures for the manually selected Windows pages.
        let samples: [TextFileCodec.Format: (String, Data)] = [
            .big5: ("中文", Data([164, 164, 164, 229])),
            .shiftJIS: ("日本語", Data([147, 250, 150, 123, 140, 234])),
            .korean: ("한국어", Data([199, 209, 177, 185, 190, 238])),
            .thai: ("ภาษาไทย", Data([192, 210, 201, 210, 228, 183, 194])),
            .cp1250: ("Łódź", Data([163, 243, 100, 159])),
            .cp1251: ("Привет", Data([207, 240, 232, 226, 229, 242])),
            .cp1252: ("€ café", Data([128, 32, 99, 97, 102, 233])),
            .cp1253: ("Ελλάδα", Data([197, 235, 235, 220, 228, 225])),
            .cp1254: ("İstanbul", Data([221, 115, 116, 97, 110, 98, 117, 108])),
            .cp1255: ("שלום", Data([249, 236, 229, 237])),
            .cp1256: ("مرحبا", Data([227, 209, 205, 200, 199])),
            .cp1257: ("Rīga", Data([82, 238, 103, 97])),
            .cp1258: ("Đôi", Data([208, 244, 105])),
            .latin1: ("café", Data([99, 97, 102, 233])),
            .iso2: ("Ł", Data([163])),
            .iso3: ("Ħ", Data([161])),
            .iso4: ("Ā", Data([192])),
            .iso5: ("Я", Data([207])),
            .iso6: ("ع", Data([217])),
            .iso7: ("Ω", Data([217])),
            .iso8: ("ש", Data([249])),
            .iso9: ("ğ", Data([240])),
            .iso10: ("Ā", Data([192])),
            .iso11: ("ก", Data([161])),
            .iso13: ("Ģ", Data([204])),
            .iso14: ("Ẁ", Data([168])),
            .iso15: ("€", Data([164])),
            .iso16: ("Ș", Data([170])),
            .cp437: ("Ç", Data([128])),
            .cp720: ("ع", Data([227])),
            .cp737: ("Ω", Data([151])),
            .cp775: ("Ā", Data([160])),
            .cp850: ("ø", Data([155])),
            .cp852: ("Ł", Data([157])),
            .cp855: ("Я", Data([224])),
            .cp857: ("ğ", Data([167])),
            .cp858: ("€", Data([213])),
            .cp860: ("ã", Data([132])),
            .cp861: ("Þ", Data([141])),
            .cp862: ("ש", Data([153])),
            .cp863: ("é", Data([130])),
            .cp865: ("ø", Data([155])),
            .cp866: ("Я", Data([159])),
            .cp869: ("Ω", Data([213])),
            .cp936: ("简体", Data([188, 242, 204, 229])),
            .eucKR: ("한국어", Data([199, 209, 177, 185, 190, 238])),
            .macCyrillic: ("Я", Data([159])),
            .koi8u: ("Ї", Data([183])),
            .koi8r: ("Я", Data([241])),
        ]
        for format in TextFileCodec.Format.allCases {
            let sample = samples[format]
            precondition(format.manual == (sample != nil))
            let first = sample?.0 ?? "中文🙂"
            let content = first + "\r\nSELECT 1\nA\rB"
            if let (text, bytes) = sample {
                precondition(TextFileCodec.decode(bytes, as: format) == text, format.rawValue)
                precondition(TextFileCodec.encode(text, format: format) == bytes, format.rawValue)
                precondition(TextFileCodec.encode("🙂", format: format) == nil)
            }
            let url = root.appendingPathComponent(format.rawValue + ".sql")
            let original = TextFileCodec.encode(content, format: format)!
            if format == .utf16LEPlain || format == .utf16BEPlain {
                let independent = content.data(using: format == .utf16LEPlain ? .utf16LittleEndian : .utf16BigEndian)!
                precondition(original == independent)
            }
            try original.write(to: url)
            app.openFiles([url], preferred: sample == nil ? nil : format)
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
                let expected = [first, "SELECT 1", "A", "B"].joined(separator: ending.separator)
                precondition(disk == TextFileCodec.encode(expected, format: format))
                try app.reloadFromDisk(index)
                precondition(editor.string.utf8.elementsEqual(expected.utf8))
            }
            warnings = 0
        }
        precondition(TextFileCodec.singleBytePages.count == 44)
        for format in TextFileCodec.singleBytePages.keys {
            for value in 0...255 {
                let byte = Data([UInt8(value)])
                if let text = TextFileCodec.decode(byte, as: format) {
                    precondition(TextFileCodec.encode(text, format: format) == byte)
                }
            }
        }
        precondition(TextFileCodec.decode(Data([0x81]), as: .cp1252) == nil)
        precondition(TextFileCodec.encode("\u{FFFD}", format: .cp1252) == nil)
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
