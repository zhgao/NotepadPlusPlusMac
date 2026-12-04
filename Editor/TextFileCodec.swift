import Foundation

struct TextFileCodec {
    enum Format: String, CaseIterable { case utf8, utf8BOM, utf16LE, utf16BE, gb18030 }
    static let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
    static func decode(_ data: Data) -> (String, Format)? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(data: data.dropFirst(3), encoding: .utf8).map { ($0, .utf8BOM) } }
        if data.starts(with: [0xFF, 0xFE]) { return String(data: data.dropFirst(2), encoding: .utf16LittleEndian).map { ($0, .utf16LE) } }
        if data.starts(with: [0xFE, 0xFF]) { return String(data: data.dropFirst(2), encoding: .utf16BigEndian).map { ($0, .utf16BE) } }
        if let text = String(data: data, encoding: .utf8) { return (text, .utf8) }
        if let text = String(data: data, encoding: gb) { return (text, .gb18030) }
        return nil
    }
    static func encode(_ text: String, format: Format) -> Data? {
        let encoding: String.Encoding
        let prefix: [UInt8]
        switch format {
        case .utf8: encoding = .utf8; prefix = []
        case .utf8BOM: encoding = .utf8; prefix = [0xEF, 0xBB, 0xBF]
        case .utf16LE: encoding = .utf16LittleEndian; prefix = [0xFF, 0xFE]
        case .utf16BE: encoding = .utf16BigEndian; prefix = [0xFE, 0xFF]
        case .gb18030: encoding = gb; prefix = []
        }
        guard let bytes = text.data(using: encoding, allowLossyConversion: false), String(data: bytes, encoding: encoding) == text else { return nil }
        return Data(prefix) + bytes
    }
    static func decode(_ data: Data, as format: Format) -> String? {
        let bom: [UInt8], encoding: String.Encoding
        switch format {
        case .utf8: bom = []; encoding = .utf8
        case .utf8BOM: bom = [0xEF, 0xBB, 0xBF]; encoding = .utf8
        case .utf16LE: bom = [0xFF, 0xFE]; encoding = .utf16LittleEndian
        case .utf16BE: bom = [0xFE, 0xFF]; encoding = .utf16BigEndian
        case .gb18030: bom = []; encoding = gb
        }
        let bytes = !bom.isEmpty && data.starts(with: bom) ? Data(data.dropFirst(bom.count)) : data
        guard let text = String(data: bytes, encoding: encoding),
              text.data(using: encoding, allowLossyConversion: false) == bytes else { return nil }
        return text
    }
    static func label(_ format: Format) -> String {
        switch format { case .utf8: return "UTF-8"; case .utf8BOM: return "UTF-8 BOM"; case .utf16LE: return "UTF-16 LE"; case .utf16BE: return "UTF-16 BE"; case .gb18030: return "GB18030" }
    }
}
