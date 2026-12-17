import Foundation

// Fixed-cell model for rectangular operations. Keep UTF-16 offsets separate from cells.
enum DisplayColumns {
    private static let wide = try! NSRegularExpression(pattern: #"[\p{ea=W}\p{ea=F}]"#)

    static func advance(_ character: Character, from column: Int, tabWidth: Int) -> Int {
        if character == "\t" { return tabWidth - column % tabWidth }
        if character.isASCII { return 1 }
        let scalars = character.unicodeScalars
        guard let first = scalars.first else { return 1 }
        if first.properties.isEmojiPresentation || scalars.contains("\u{20E3}") ||
            (first.properties.isEmoji && scalars.contains("\u{FE0F}")) { return 2 }
        if (0x4E00...0x9FFF).contains(first.value) { return 2 }
        let base = String(first)
        return wide.firstMatch(in: base, range: NSRange(location: 0, length: base.utf16.count)) == nil ? 1 : 2
    }

    static func count(_ text: String, tabWidth: Int) -> Int {
        var column = 0
        for character in text { column += advance(character, from: column, tabWidth: tabWidth) }
        return column
    }

    static func copy(_ line: String, columns: Range<Int>, tabWidth: Int, pad: Bool = true) -> String {
        guard !columns.isEmpty else { return "" }
        var result = "", column = 0
        for character in line {
            if column >= columns.upperBound { break }
            let next = column + advance(character, from: column, tabWidth: tabWidth)
            if next > columns.lowerBound {
                if character == "\t" {
                    let cells = min(next, columns.upperBound) - max(column, columns.lowerBound)
                    result += String(repeating: " ", count: cells)
                } else { result.append(character) }
            }
            column = next
        }
        guard pad else { return result }
        let padding = max(0, columns.upperBound - max(column, columns.lowerBound))
        return result + String(repeating: " ", count: padding)
    }
}
