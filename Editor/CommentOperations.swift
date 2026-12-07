import Foundation

enum CommentOperations {
    enum LineAction { case toggle, add, remove }
    static func linePrefix(for language: SyntaxLanguage) -> String? {
        switch language {
        case .sql: return "--"
        case .python: return "#"
        case .javascript, .swift, .c, .cpp, .java, .go: return "//"
        case .plain, .json: return nil
        }
    }
    static func hasBlockComments(_ language: SyntaxLanguage) -> Bool {
        linePrefix(for: language) != nil && language != .python
    }
    private static func valid(_ selection: NSRange, in text: NSString) -> Bool {
        selection.location != NSNotFound && selection.location >= 0 && selection.length >= 0 &&
        selection.location <= text.length && selection.length <= text.length - selection.location
    }
    static func lines(_ string: String, selection: NSRange, language: SyntaxLanguage, action: LineAction) -> LineOperations.Edit? {
        let text = string as NSString
        guard valid(selection, in: text), let prefix = linePrefix(for: language) else { return nil }
        let first = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let last = text.lineRange(for: NSRange(location: selection.length == 0 ? selection.location : NSMaxRange(selection) - 1, length: 0))
        let range = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        var changes: [(range: NSRange, replacement: String)] = []
        var position = range.location
        repeat {
            var end = 0, contentEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: NSRange(location: position, length: 0))
            var anchor = position
            while anchor < contentEnd && (text.character(at: anchor) == 32 || text.character(at: anchor) == 9) { anchor += 1 }
            let prefixLength = (prefix as NSString).length
            let commented = contentEnd - anchor >= prefixLength && text.substring(with: NSRange(location: anchor, length: prefixLength)) == prefix
            if action == .remove || (action == .toggle && commented) {
                if commented {
                    var count = prefixLength
                    if anchor + count < contentEnd && text.character(at: anchor + count) == 32 { count += 1 }
                    changes.append((NSRange(location: anchor, length: count), ""))
                }
            } else if action == .toggle || !commented {
                changes.append((NSRange(location: anchor, length: 0), prefix + " "))
            }
            guard end > position else { break }
            position = end
        } while position < NSMaxRange(range)
        guard !changes.isEmpty else { return nil }
        let result = NSMutableString(string: text.substring(with: range))
        for change in changes.reversed() {
            result.replaceCharacters(in: NSRange(location: change.range.location - range.location, length: change.range.length), with: change.replacement)
        }
        func mapped(_ point: Int, includeInsertion: Bool) -> Int {
            var delta = 0
            for change in changes {
                let start = change.range.location, end = NSMaxRange(change.range)
                if point < start { break }
                if change.range.length == 0 {
                    if point > start || includeInsertion { delta += (change.replacement as NSString).length }
                } else if point < end { return start + delta }
                else { delta -= change.range.length }
            }
            return point + delta
        }
        let start = mapped(selection.location, includeInsertion: selection.length == 0)
        let end = selection.length == 0 ? start : mapped(NSMaxRange(selection), includeInsertion: false)
        return LineOperations.Edit(range: range, replacement: result as String, selection: NSRange(location: start, length: max(0, end - start)))
    }
    static func block(_ string: String, selection: NSRange, language: SyntaxLanguage, remove: Bool) -> LineOperations.Edit? {
        let text = string as NSString
        guard valid(selection, in: text), linePrefix(for: language) != nil else { return nil }
        guard hasBlockComments(language) else { return lines(string, selection: selection, language: language, action: remove ? .remove : .add) }
        if !remove {
            return LineOperations.Edit(range: selection, replacement: "/*" + text.substring(with: selection) + "*/", selection: NSRange(location: selection.location + 2, length: selection.length))
        }
        // Use lexical comment ranges so delimiters inside strings are never removed.
        var enclosing: NSRange?
        for token in SyntaxHighlighter.tokens(in: string, language: language) where token.kind == .comment && token.range.location <= selection.location {
            guard text.substring(with: token.range).hasPrefix("/*") else { continue }
            var end = NSMaxRange(token.range)
            if language == .swift || language == .sql {
                var position = token.range.location + 2, depth = 1
                while position + 1 < text.length && depth > 0 {
                    let a = text.character(at: position), b = text.character(at: position + 1)
                    if a == 47 && b == 42 { depth += 1; position += 2 }
                    else if a == 42 && b == 47 { depth -= 1; position += 2 }
                    else { position += 1 }
                }
                guard depth == 0 else { continue }
                end = position
            } else if !text.substring(with: token.range).hasSuffix("*/") { continue }
            if end >= NSMaxRange(selection) {
                enclosing = NSRange(location: token.range.location, length: end - token.range.location)
                break
            }
        }
        guard let range = enclosing, range.length >= 4 else { return nil }
        func mapped(_ point: Int) -> Int { range.location + min(max(0, point - range.location - 2), range.length - 4) }
        let start = mapped(selection.location), end = mapped(NSMaxRange(selection))
        return LineOperations.Edit(range: range, replacement: text.substring(with: NSRange(location: range.location + 2, length: range.length - 4)), selection: NSRange(location: start, length: end - start))
    }
}
