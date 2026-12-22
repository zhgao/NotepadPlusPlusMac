import Foundation

enum SyntaxLanguage: String, CaseIterable {
    case plain = "普通文本", sql = "SQL", python = "Python", javascript = "JavaScript", json = "JSON"
    case swift = "Swift", c = "C", cpp = "C++", java = "Java", go = "Go"
    static func detect(_ url: URL) -> SyntaxLanguage {
        switch url.pathExtension.lowercased() {
        case "sql": return .sql
        case "py", "pyw": return .python
        case "js", "mjs", "cjs": return .javascript
        case "json": return .json
        case "swift": return .swift
        case "c": return .c
        case "cc", "cpp", "cxx", "h", "hh", "hpp", "hxx": return .cpp
        case "java": return .java
        case "go": return .go
        default: return .plain
        }
    }
}

enum SyntaxHighlighter {
    enum Kind { case comment, string, number, keyword }
    struct Token {
        let range: NSRange
        let kind: Kind
        // String fragments after an interpolation share the outer fold start.
        var literalStart: Int? = nil
    }
    private static let words: [SyntaxLanguage: Set<String>] = [
        .sql: Set("SELECT FROM WHERE INSERT TOP PERCENT INTO VALUES OUTPUT INSERTED DELETED UPDATE SET DELETE CREATE ALTER DROP TABLE JOIN LEFT RIGHT INNER OUTER ON AS AND OR NOT NULL IS IN EXISTS LIKE BETWEEN ORDER BY GROUP HAVING LIMIT OFFSET UNION ALL DISTINCT CASE WHEN THEN ELSE END PRIMARY KEY FOREIGN REFERENCES DEFAULT INDEX VIEW WITH RECURSIVE TRANSACTION COMMIT ROLLBACK TRUE FALSE BEGIN DECLARE FUNCTION PROCEDURE RETURNS RETURN LANGUAGE REPLACE DO IF ELSIF ELSEIF FOR FOREACH LOOP WHILE REPEAT UNTIL EXCEPTION RAISE EXIT CONTINUE PERFORM".split(separator: " ").map(String.init)),
        .python: Set("False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case".split(separator: " ").map(String.init)),
        .javascript: Set("async await break case catch class const continue debugger default delete do else export extends false finally for function if import in instanceof let new null of return static super switch this throw true try typeof undefined var void while yield".split(separator: " ").map(String.init)),
        .json: ["true", "false", "null"],
        .swift: Set("associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private protocol public rethrows static struct subscript typealias var break case continue default defer do else fallthrough for guard if in repeat return switch where while as Any catch false is nil super self Self throw throws true try async await actor some any nonisolated borrowing consuming".split(separator: " ").map(String.init)),
        .c: Set("auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while _Bool _Complex _Atomic _Generic _Noreturn _Static_assert _Thread_local".split(separator: " ").map(String.init)),
        .cpp: Set("alignas alignof and asm auto bool break case catch char char8_t char16_t char32_t class concept const constexpr consteval constinit const_cast continue co_await co_return co_yield decltype default delete do double dynamic_cast else enum explicit export extern false float for friend goto if inline int long mutable namespace new noexcept nullptr operator or private protected public register reinterpret_cast requires return short signed sizeof static static_assert static_cast struct switch template this thread_local throw true try typedef typeid typename union unsigned using virtual void volatile wchar_t while xor".split(separator: " ").map(String.init)),
        .java: Set("abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false null var record sealed permits yield".split(separator: " ").map(String.init)),
        .go: Set("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var true false nil iota".split(separator: " ").map(String.init))
    ]
    static func keywords(for language: SyntaxLanguage) -> Set<String> { words[language] ?? [] }
    static func tokens(in text: String, language: SyntaxLanguage, foldOnly: Bool = false,
                       cancellation: SearchCancellation? = nil) -> [Token] {
        guard language != .plain, cancellation?.isCancelled != true else { return [] }
        var literals = [Token]()
        let scanned = language == .python || language == .sql || language == .swift || language == .cpp || language == .javascript
        let source = scanned ? maskedSource(text, language: language, tokens: &literals, cancellation: cancellation) : text
        // The fold parser reads punctuation and SQL block keywords directly.
        // Literal scanners also emit GO boundaries and routine delimiters.
        if foldOnly && scanned { return literals }
        let comment: String
        switch language { case .c, .java, .go: comment = "//[^\\r\\n]*|/\\*[\\s\\S]*?(?:\\*/|$)"; default: comment = "(?!)" }
        let string: String
        switch language {
        case .python, .sql, .swift, .cpp, .javascript: string = "(?!)"
        case .java: string = "\"\"\"[\\s\\S]*?(?:\"\"\"|$)|\"(?:\\\\.|[^\"\\\\\\r\\n])*\"?" + "|'(?:\\\\.|[^'\\\\\\r\\n])*'?"
        case .c: string = "\"(?:\\\\.|[^\"\\\\\\r\\n])*\"?|'(?:\\\\.|[^'\\\\\\r\\n])*'?"
        case .go: string = "`[^`]*`?|\"(?:\\\\.|[^\"\\\\\\r\\n])*\"?|'(?:\\\\.|[^'\\\\\\r\\n])*'?"
        default: string = "\"(?:\\\\.|[^\"\\\\\\r\\n])*\"?"
        }
        var pattern = "(?<comment>\(comment))|(?<string>\(string))|(?<number>\\b(?:0[xX][0-9a-fA-F]+|[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)\\b)|(?<word>\\b[A-Za-z_][A-Za-z_0-9]*\\b)"
        if foldOnly { pattern = "(?<comment>\(comment))|(?<string>\(string))" }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var ordinary: [Token] = []
        regex.enumerateMatches(in: source, options: [.reportProgress], range: NSRange(location: 0, length: ns.length)) { m, _, stop in
            if cancellation?.isCancelled == true { stop.pointee = true; return }
            guard let m else { return }
            let kind: Kind
            if m.range(withName: "comment").location != NSNotFound { kind = .comment }
            else if m.range(withName: "string").location != NSNotFound { kind = .string }
            else if m.range(withName: "number").location != NSNotFound { kind = .number }
            else {
                let word = ns.substring(with: m.range)
                let key = language == .sql ? word.uppercased() : word
                guard words[language]?.contains(key) == true else { return }
                kind = .keyword
            }
            ordinary.append(Token(range: m.range, kind: kind))
        }
        guard cancellation?.isCancelled != true else { return [] }
        guard !literals.isEmpty else { return ordinary }
        return (literals + ordinary).sorted { $0.range.location < $1.range.location }
    }
}
