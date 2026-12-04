import Foundation

enum SyntaxLanguage: String, CaseIterable {
    case plain = "普通文本", sql = "SQL", python = "Python", javascript = "JavaScript", json = "JSON"
    static func detect(_ url: URL) -> SyntaxLanguage {
        switch url.pathExtension.lowercased() {
        case "sql": return .sql
        case "py", "pyw": return .python
        case "js", "mjs", "cjs": return .javascript
        case "json": return .json
        default: return .plain
        }
    }
}

enum SyntaxHighlighter {
    enum Kind { case comment, string, number, keyword }
    struct Token { let range: NSRange; let kind: Kind }
    private static let words: [SyntaxLanguage: Set<String>] = [
        .sql: Set("SELECT FROM WHERE INSERT INTO VALUES UPDATE SET DELETE CREATE ALTER DROP TABLE JOIN LEFT RIGHT INNER OUTER ON AS AND OR NOT NULL IS IN EXISTS LIKE BETWEEN ORDER BY GROUP HAVING LIMIT OFFSET UNION ALL DISTINCT CASE WHEN THEN ELSE END PRIMARY KEY FOREIGN REFERENCES DEFAULT INDEX VIEW WITH RECURSIVE TRANSACTION COMMIT ROLLBACK TRUE FALSE".split(separator: " ").map(String.init)),
        .python: Set("False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case".split(separator: " ").map(String.init)),
        .javascript: Set("async await break case catch class const continue debugger default delete do else export extends false finally for function if import in instanceof let new null of return static super switch this throw true try typeof undefined var void while yield".split(separator: " ").map(String.init)),
        .json: ["true", "false", "null"]
    ]
    static func tokens(in text: String, language: SyntaxLanguage) -> [Token] {
        guard language != .plain else { return [] }
        let comment: String
        switch language { case .sql: comment = "--[^\\r\\n]*|#[^\\r\\n]*|/\\*[\\s\\S]*?(?:\\*/|$)"; case .python: comment = "#[^\\r\\n]*"; case .javascript: comment = "//[^\\r\\n]*|/\\*[\\s\\S]*?(?:\\*/|$)"; default: comment = "(?!)" }
        let string: String
        switch language {
        case .sql: string = "'(?:''|\\\\[\\s\\S]|[^'])*'?|\"(?:\"\"|[^\"])*\"?|`[^`]*`?"
        case .python: string = "\"\"\"[\\s\\S]*?(?:\"\"\"|$)|'''[\\s\\S]*?(?:'''|$)|\"(?:\\\\.|[^\"\\\\\\r\\n])*\"?|'(?:\\\\.|[^'\\\\\\r\\n])*'?"
        case .javascript: string = "\"(?:\\\\.|[^\"\\\\\\r\\n])*\"?|'(?:\\\\.|[^'\\\\\\r\\n])*'?|`(?:\\\\[\\s\\S]|[^`\\\\])*`?"
        default: string = "\"(?:\\\\.|[^\"\\\\\\r\\n])*\"?"
        }
        let pattern = "(?<comment>\(comment))|(?<string>\(string))|(?<number>\\b(?:0[xX][0-9a-fA-F]+|[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)\\b)|(?<word>\\b[A-Za-z_][A-Za-z_0-9]*\\b)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            if m.range(withName: "comment").location != NSNotFound { return Token(range: m.range, kind: .comment) }
            if m.range(withName: "string").location != NSNotFound { return Token(range: m.range, kind: .string) }
            if m.range(withName: "number").location != NSNotFound { return Token(range: m.range, kind: .number) }
            let word = ns.substring(with: m.range); let key = language == .sql ? word.uppercased() : word
            return words[language]?.contains(key) == true ? Token(range: m.range, kind: .keyword) : nil
        }
    }
}
