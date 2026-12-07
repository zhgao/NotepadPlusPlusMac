import Foundation

enum BracketMatching {
    static func match(in string: String, at caret: Int, language: SyntaxLanguage) -> NSRange? {
        let text = string as NSString
        guard caret >= 0, caret <= text.length else { return nil }
        let pairs: [unichar: unichar] = [40: 41, 91: 93, 123: 125]
        let reverse = Dictionary(uniqueKeysWithValues: pairs.map { ($1, $0) })
        let ignored = SyntaxHighlighter.tokens(in: string, language: language)
            .filter { $0.kind == .comment || $0.kind == .string }.map(\.range)
        func isIgnored(_ position: Int) -> Bool {
            var low = 0, high = ignored.count
            while low < high {
                let mid = (low + high) / 2
                if NSMaxRange(ignored[mid]) <= position { low = mid + 1 } else { high = mid }
            }
            return low < ignored.count && ignored[low].location <= position
        }
        let candidates = [caret, caret - 1].filter { $0 >= 0 && $0 < text.length }
        guard let source = candidates.first(where: { position in
            let unit = text.character(at: position)
            return (pairs[unit] != nil || reverse[unit] != nil) && !isIgnored(position)
        }) else { return nil }
        let forwards = pairs[text.character(at: source)] != nil
        let opening = forwards ? pairs : reverse
        let closing = forwards ? reverse : pairs
        var stack: [unichar] = []
        var position = source
        while position >= 0 && position < text.length {
            if !isIgnored(position) {
                let unit = text.character(at: position)
                if let expected = opening[unit] { stack.append(expected) }
                else if closing[unit] != nil {
                    guard stack.popLast() == unit else { return nil }
                    if stack.isEmpty { return NSRange(location: position, length: 1) }
                }
            }
            position += forwards ? 1 : -1
        }
        return nil
    }
}
