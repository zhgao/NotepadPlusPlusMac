import Foundation

enum CaseConversion {
    enum Mode: Int, CaseIterable {
        case uppercase, lowercase, proper, properBlend, sentence, sentenceBlend, invert, random
        var title: String {
            switch self {
            case .uppercase: return "大写"
            case .lowercase: return "小写"
            case .proper: return "词首大写"
            case .properBlend: return "词首大写（保留其余大小写）"
            case .sentence: return "句首大写"
            case .sentenceBlend: return "句首大写（保留其余大小写）"
            case .invert: return "反转大小写"
            case .random: return "随机大小写"
            }
        }
    }
    static func convert(_ string: String, mode: Mode, randomUppercase: () -> Bool = { Bool.random() }) -> String {
        if mode == .uppercase { return string.uppercased() }
        if mode == .lowercase { return string.lowercased() }
        let characters = Array(string)
        func letter(_ c: Character) -> Bool { c.unicodeScalars.contains { CharacterSet.letters.contains($0) } }
        func alphanumeric(_ c: Character) -> Bool { c.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } }
        func quote(_ c: Character) -> Bool { c == "'" || c == "’" || c == "‘" }
        var result = "", newSentence = true, seenCR = false, seenLF = false
        result.reserveCapacity(string.utf8.count)
        for (i, character) in characters.enumerated() {
            let raw = String(character)
            switch mode {
            case .proper, .properBlend:
                if letter(character) {
                    let contraction = i >= 2 && quote(characters[i - 1]) && alphanumeric(characters[i - 2])
                    let first = i == 0 || !alphanumeric(characters[i - 1])
                    result += first && !contraction ? raw.uppercased() : (mode == .proper ? raw.lowercased() : raw)
                } else { result += raw }
            case .sentence, .sentenceBlend:
                if letter(character) {
                    var value = newSentence ? raw.uppercased() : (mode == .sentence ? raw.lowercased() : raw)
                    newSentence = false; seenCR = false; seenLF = false
                    // Match the Windows editor's standalone English "I" / "I'm" exception.
                    if value == "i", i > 0, i + 1 < characters.count,
                       characters[i - 1].isWhitespace || characters[i - 1] == "(" || characters[i - 1] == "\"",
                       characters[i + 1].isWhitespace || characters[i + 1] == "'" { value = "I" }
                    result += value
                } else {
                    result += raw
                    if character == "." || character == "!" || character == "?" {
                        newSentence = i + 1 < characters.count && !alphanumeric(characters[i + 1])
                    }
                    // Swift groups CRLF into one Character; count its two EOL units independently.
                    for scalar in character.unicodeScalars {
                        if scalar.value == 13 { if seenCR { newSentence = true }; seenCR = true }
                        if scalar.value == 10 { if seenLF { newSentence = true }; seenLF = true }
                    }
                }
            case .invert:
                result += raw == raw.lowercased() ? raw.uppercased() : raw.lowercased()
            case .random:
                result += letter(character) ? (randomUppercase() ? raw.uppercased() : raw.lowercased()) : raw
            case .uppercase, .lowercase: break
            }
        }
        return result
    }
}
