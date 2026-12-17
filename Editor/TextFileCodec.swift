import Foundation

struct TextFileCodec {
    enum Format: String, CaseIterable { case utf8, utf8BOM, utf16LE, utf16BE, gb18030, utf16LEPlain, utf16BEPlain }
    static let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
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
        let encoding: String.Encoding
        let prefix: [UInt8]
        switch format {
        case .utf8: encoding = .utf8; prefix = []
        case .utf8BOM: encoding = .utf8; prefix = [0xEF, 0xBB, 0xBF]
        case .utf16LE: encoding = .utf16LittleEndian; prefix = [0xFF, 0xFE]
        case .utf16BE: encoding = .utf16BigEndian; prefix = [0xFE, 0xFF]
        case .utf16LEPlain: encoding = .utf16LittleEndian; prefix = []
        case .utf16BEPlain: encoding = .utf16BigEndian; prefix = []
        case .gb18030: encoding = gb; prefix = []
        }
        // Foundation strips a leading U+FEFF when decoding UTF-8. The file
        // signature and an actual first text character must remain distinct.
        if encoding == .utf8 { return Data(prefix) + Data(text.utf8) }
        guard let bytes = text.data(using: encoding, allowLossyConversion: false), let decoded = String(data: bytes, encoding: encoding), decoded.utf8.elementsEqual(text.utf8) else { return nil }
        return Data(prefix) + bytes
    }
    static func decode(_ data: Data, as format: Format) -> String? {
        let bom: [UInt8], encoding: String.Encoding
        switch format {
        case .utf8: bom = []; encoding = .utf8
        case .utf8BOM: bom = [0xEF, 0xBB, 0xBF]; encoding = .utf8
        case .utf16LE: bom = [0xFF, 0xFE]; encoding = .utf16LittleEndian
        case .utf16BE: bom = [0xFE, 0xFF]; encoding = .utf16BigEndian
        case .utf16LEPlain: bom = []; encoding = .utf16LittleEndian
        case .utf16BEPlain: bom = []; encoding = .utf16BigEndian
        case .gb18030: bom = []; encoding = gb
        }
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
        switch format { case .utf8: return "UTF-8"; case .utf8BOM: return "UTF-8 BOM"; case .utf16LE: return "UTF-16 LE"; case .utf16BE: return "UTF-16 BE"; case .utf16LEPlain: return "UTF-16 LE（无 BOM）"; case .utf16BEPlain: return "UTF-16 BE（无 BOM）"; case .gb18030: return "GB18030" }
    }
}
