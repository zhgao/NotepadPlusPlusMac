import Foundation

enum WordCompletion {
    static func candidates(in string: String, partialRange: NSRange, language: SyntaxLanguage) -> [String] {
        let text = string as NSString
        guard partialRange.location != NSNotFound, partialRange.location >= 0, partialRange.length > 0,
              partialRange.location <= text.length, partialRange.length <= text.length - partialRange.location else { return [] }
        let prefix = text.substring(with: partialRange)
        let folded = prefix.lowercased()
        var candidates: [String: String] = [:]
        func add(_ word: String) {
            guard word != prefix, word.lowercased().hasPrefix(folded) else { return }
            let key = word.lowercased()
            if candidates[key] == nil { candidates[key] = word }
        }
        for word in SyntaxHighlighter.keywords(for: language).sorted() { add(word) }
        let start = max(0, partialRange.location - 50_000)
        let end = min(text.length, NSMaxRange(partialRange) + 50_000)
        let expression = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_])[\\p{L}_][\\p{L}\\p{N}_]*")
        expression.enumerateMatches(in: string, options: [.withTransparentBounds], range: NSRange(location: start, length: end - start)) { match, _, _ in
            guard let match, match.range != partialRange else { return }
            if NSMaxRange(match.range) == end && end < text.length { return }
            add(text.substring(with: match.range))
        }
        return Array(candidates.values.sorted().prefix(100))
    }
}
