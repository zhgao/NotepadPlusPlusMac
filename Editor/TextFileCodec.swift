import Foundation

struct TextFileCodec {
    enum Format: String, CaseIterable {
        case utf8, utf8BOM, utf16LE, utf16BE, gb18030, utf16LEPlain, utf16BEPlain
        case big5, shiftJIS, korean, thai, cp1250, cp1251, cp1252, cp1253, cp1254, cp1255, cp1256, cp1257, cp1258, latin1

        case iso2, iso3, iso4, iso5, iso6, iso7, iso8, iso9
        case iso10, iso11, iso13, iso14, iso15, iso16, cp437, cp720
        case cp737, cp775, cp850, cp852, cp855, cp857, cp858, cp860
        case cp861, cp862, cp863, cp865, cp866, cp869, cp936, eucKR
        case macCyrillic, koi8u, koi8r

        // Keep the Windows mappings explicit. Standard Shift-JIS can turn
        // backslashes in paths into yen signs on macOS.
        var codePage: String? {
            switch self {
            case .big5: return "cp950"
            case .shiftJIS: return "cp932"
            case .korean: return "windows-949"
            case .cp936: return "cp936"
            case .eucKR: return "euc-kr"
            default: return nil
            }
        }

        var manual: Bool { codePage != nil || TextFileCodec.singleBytePages[self] != nil }

        var menuGroup: String? {
            guard manual else { return nil }
            if codePage != nil { return "东亚" }
            switch self {
            case .koi8u, .koi8r, .macCyrillic: return "西里尔文"
            case .thai, .cp1250, .cp1251, .cp1252, .cp1253, .cp1254, .cp1255, .cp1256, .cp1257, .cp1258:
                return "Windows"
            default: return rawValue.hasPrefix("cp") ? "DOS" : "ISO-8859"
            }
        }

        var layout: (encoding: String.Encoding, bom: [UInt8])? {
            switch self {
            case .utf8: return (.utf8, [])
            case .utf8BOM: return (.utf8, [0xEF, 0xBB, 0xBF])
            case .utf16LE: return (.utf16LittleEndian, [0xFF, 0xFE])
            case .utf16BE: return (.utf16BigEndian, [0xFE, 0xFF])
            case .utf16LEPlain: return (.utf16LittleEndian, [])
            case .utf16BEPlain: return (.utf16BigEndian, [])
            case .gb18030: return (TextFileCodec.gb, [])
            default:
                guard let codePage else { return nil }
                let code = CFStringConvertIANACharSetNameToEncoding(codePage as CFString)
                guard code != kCFStringEncodingInvalidId else { return nil }
                return (String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(code)), [])
            }
        }
    }
    // System single-byte converters vary by OS release and sometimes
    // substitute a different character for a valid Windows byte.
    struct SingleBytePage {
        private let scalars: [Unicode.Scalar]
        private let bytes: [Unicode.Scalar: UInt8]

        init(_ upper: String) {
            precondition(upper.unicodeScalars.count == 128)
            scalars = (0...127).map { Unicode.Scalar($0)! } + Array(upper.unicodeScalars)
            var reverse = [Unicode.Scalar: UInt8]()
            for (i, scalar) in scalars.enumerated() where scalar.value != 0xFFFD {
                reverse[scalar] = UInt8(i)
            }
            bytes = reverse
        }

        func encode(_ text: String) -> Data? {
            var result = Data()
            result.reserveCapacity(text.utf8.count)
            for scalar in text.unicodeScalars {
                guard let byte = bytes[scalar] else { return nil }
                result.append(byte)
            }
            return result
        }

        func decode(_ data: Data) -> String? {
            var result = String.UnicodeScalarView()
            result.reserveCapacity(data.count)
            for byte in data {
                let scalar = scalars[Int(byte)]
                guard scalar.value != 0xFFFD else { return nil }
                result.append(scalar)
            }
            return String(result)
        }
    }
    static let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
    static func read(_ data: Data, preferred: Format?) -> (String, Format)? {
        guard let preferred else { return decode(data) }
        guard let text = decode(data, as: preferred),
              encode(text, format: preferred) == data else { return nil }
        return (text, preferred)
    }

    static func decode(_ data: Data) -> (String, Format)? {
        // A signature commits us to that encoding. Never retry a malformed
        // payload as a different encoding or silently drop incomplete units.
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return decode(data, as: .utf8BOM).map { ($0, .utf8BOM) } }
        if data.starts(with: [0xFF, 0xFE]) { return decode(data, as: .utf16LE).map { ($0, .utf16LE) } }
        if data.starts(with: [0xFE, 0xFF]) { return decode(data, as: .utf16BE).map { ($0, .utf16BE) } }
        if let format = likelyUTF16(data), let text = decode(data, as: format),
           !text.unicodeScalars.contains(where: { $0.value < 32 && ![9, 10, 13].contains($0.value) }) {
            return (text, format)
        }
        if let text = decode(data, as: .utf8) { return (text, .utf8) }
        if let text = decode(data, as: .gb18030) { return (text, .gb18030) }
        guard let format = hanByteOrder(data), let text = decode(data, as: format),
              text.unicodeScalars.allSatisfy({ isHanText($0.value) }) else { return nil }
        return (text, format)
    }

    private static func isHanText(_ value: UInt32) -> Bool {
        switch value {
        case 0x4E00...0x9FFF, 9, 10, 13, 32, 0x3001, 0x3002, 0xFF01, 0xFF0C, 0xFF1A, 0xFF1B, 0xFF1F:
            return true
        default: return false
        }
    }

    // Ordinary ASCII pairs can spell Han characters in either byte order.
    // Require non-ASCII evidence and reject ties, even for a plausible reading.
    private static func hanByteOrder(_ data: Data) -> Format? {
        guard data.count >= 4, data.count.isMultiple(of: 2) else { return nil }
        let sample = data.prefix(8192)
        guard sample.contains(where: { $0 >= 128 }) else { return nil }
        func matches(littleEndian: Bool) -> Bool {
            var count = 0
            for i in stride(from: sample.startIndex, to: sample.endIndex, by: 2) {
                let a = UInt32(sample[i]), b = UInt32(sample[i + 1])
                let value = littleEndian ? (b << 8) | a : (a << 8) | b
                guard isHanText(value) else { return false }
                if (0x4E00...0x9FFF).contains(value) { count += 1 }
            }
            return count >= 2
        }
        let le = matches(littleEndian: true), be = matches(littleEndian: false)
        guard le != be else { return nil }
        return le ? .utf16LEPlain : .utf16BEPlain
    }

    // Only infer byte order when printable ASCII or spacing consistently
    // pairs with a zero in the same byte lane. Other text needs explicit input.
    private static func likelyUTF16(_ data: Data) -> Format? {
        guard data.count >= 8, data.count.isMultiple(of: 2) else { return nil }
        let sample = data.prefix(8192)
        guard sample.contains(0) else { return nil }
        var le = 0, be = 0
        func printable(_ byte: UInt8) -> Bool { (32...126).contains(byte) || byte == 9 || byte == 10 || byte == 13 }
        for offset in stride(from: sample.startIndex, to: sample.endIndex, by: 2) {
            let a = sample[offset], b = sample[offset + 1]
            if a == 0 && b == 0 { return nil }
            if b == 0 && printable(a) { le += 1 }
            if a == 0 && printable(b) { be += 1 }
        }
        guard max(le, be) >= 4, max(le, be) * 4 >= sample.count / 2,
              max(le, be) > min(le, be) * 4 else { return nil }
        return le > be ? .utf16LEPlain : .utf16BEPlain
    }

    static func warning(for data: Data, format: Format) -> String? {
        if data.starts(with: [0xFF, 0xFE, 0, 0]) || data.starts(with: [0, 0, 0xFE, 0xFF]) {
            return "文件可能使用 UTF-32，当前不支持该编码。请核对内容或另存副本。"
        }
        if format == .utf16LEPlain || format == .utf16BEPlain {
            return "文件没有字节序标记，已按 " + label(format) + " 读取。请核对内容和字节序。"
        }
        guard format == .utf8 || format == .gb18030 else { return nil }
        if data.contains(0) { return "文件含空字节，可能是无字节序标记的 UTF-16 或二进制数据。" }
        guard data.contains(where: { $0 >= 128 }) else { return nil }
        if let candidate = hanByteOrder(data), let preview = decode(data.prefix(128), as: candidate) {
            return "文件开头也可能是 " + label(candidate) + "，预览为“" + preview + "”。请核对，必要时在“编码”菜单中按该编码重新读取。"
        }
        let other: Format = format == .utf8 ? .gb18030 : .utf8
        guard decode(data, as: other) != nil else { return nil }
        return "原文件可同时按 UTF-8 和 GB18030 读取。请先核对中文等字符，必要时在“编码”菜单中重新读取。"
    }
    static func encode(_ text: String, format: Format) -> Data? {
        if let page = singleBytePages[format] { return page.encode(text) }
        guard let (encoding, prefix) = format.layout else { return nil }
        // Foundation strips a leading U+FEFF when decoding UTF-8. The file
        // signature and an actual first text character must remain distinct.
        if encoding == .utf8 { return Data(prefix) + Data(text.utf8) }
        guard let bytes = text.data(using: encoding, allowLossyConversion: false), let decoded = String(data: bytes, encoding: encoding), decoded.utf8.elementsEqual(text.utf8) else { return nil }
        return Data(prefix) + bytes
    }
    static func decode(_ data: Data, as format: Format) -> String? {
        if let page = singleBytePages[format] { return page.decode(data) }
        guard let (encoding, bom) = format.layout else { return nil }
        let bytes = !bom.isEmpty && data.starts(with: bom) ? Data(data.dropFirst(bom.count)) : data
        if encoding == .utf8 {
            let text = String(decoding: bytes, as: UTF8.self)
            return text.utf8.elementsEqual(bytes) ? text : nil
        }
        guard let text = String(data: bytes, encoding: encoding),
              text.data(using: encoding, allowLossyConversion: false) == bytes else { return nil }
        return text
    }
    static func label(_ format: Format) -> String {
        switch format {
        case .utf8: return "UTF-8"
        case .utf8BOM: return "UTF-8 BOM"
        case .utf16LE: return "UTF-16 LE"
        case .utf16BE: return "UTF-16 BE"
        case .utf16LEPlain: return "UTF-16 LE（无 BOM）"
        case .utf16BEPlain: return "UTF-16 BE（无 BOM）"
        case .gb18030: return "GB18030"
        case .big5: return "Big5（CP950）"
        case .shiftJIS: return "Shift-JIS（CP932）"
        case .korean: return "韩文（CP949）"
        case .thai: return "TIS-620 / 泰文（CP874）"
        case .cp1250: return "Windows-1250"
        case .cp1251: return "Windows-1251"
        case .cp1252: return "Windows-1252"
        case .cp1253: return "Windows-1253"
        case .cp1254: return "Windows-1254"
        case .cp1255: return "Windows-1255"
        case .cp1256: return "Windows-1256"
        case .cp1257: return "Windows-1257"
        case .cp1258: return "Windows-1258"
        case .latin1: return "ISO-8859-1"
        case .iso2: return "ISO-8859-2"
        case .iso3: return "ISO-8859-3"
        case .iso4: return "ISO-8859-4"
        case .iso5: return "ISO-8859-5"
        case .iso6: return "ISO-8859-6"
        case .iso7: return "ISO-8859-7"
        case .iso8: return "ISO-8859-8"
        case .iso9: return "ISO-8859-9"
        case .iso10: return "ISO-8859-10"
        case .iso11: return "ISO-8859-11"
        case .iso13: return "ISO-8859-13"
        case .iso14: return "ISO-8859-14"
        case .iso15: return "ISO-8859-15"
        case .iso16: return "ISO-8859-16"
        case .cp437: return "DOS-437"
        case .cp720: return "DOS-720"
        case .cp737: return "DOS-737"
        case .cp775: return "DOS-775"
        case .cp850: return "DOS-850"
        case .cp852: return "DOS-852"
        case .cp855: return "DOS-855"
        case .cp857: return "DOS-857"
        case .cp858: return "DOS-858"
        case .cp860: return "DOS-860"
        case .cp861: return "DOS-861"
        case .cp862: return "DOS-862"
        case .cp863: return "DOS-863"
        case .cp865: return "DOS-865"
        case .cp866: return "DOS-866"
        case .cp869: return "DOS-869"
        case .cp936: return "GB2312 / GBK（CP936）"
        case .eucKR: return "EUC-KR"
        case .macCyrillic: return "Mac Cyrillic"
        case .koi8u: return "KOI8-U"
        case .koi8r: return "KOI8-R"
        }
    }
}
