import Foundation

@main struct Tests {
    static func main() {
        let text = "中文 SQL\r\n第二行\r\n"
        let formats: [TextFileCodec.Format] = [.utf8, .utf8BOM, .utf16LE, .utf16BE, .gb18030]
        for format in formats {
            guard let bytes = TextFileCodec.encode(text, format: format), let (decoded, detected) = TextFileCodec.decode(bytes) else { fatalError("Codec failed") }
            precondition(decoded == text && detected == format)
            precondition(TextFileCodec.encode(decoded, format: detected) == bytes)
        }
        precondition(TextFileCodec.decode(Data([0xEF, 0xBB, 0xBF, 0xFF])) == nil)
        let chinese = Data([0xD6, 0xD0, 0xCE, 0xC4])
        precondition(TextFileCodec.decode(chinese, as: .gb18030) == "中文")
        precondition(TextFileCodec.decode(chinese, as: .utf8) == nil)
        precondition(TextFileCodec.encode("😀", format: .gb18030) != nil)
        print("Text file encoding round trips passed")
    }
}
