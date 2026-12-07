import Foundation
@main struct Tests {
    static func main() {
        func check(_ text: String, _ position: Int, _ expected: Int?, language: SyntaxLanguage = .plain) {
            precondition(BracketMatching.match(in: text, at: position, language: language)?.location == expected)
        }
        check("([{}])", 0, 5)
        check("([{}])", 6, 0)
        check("([{}])", 1, 4)
        check("([)]", 0, nil)
        check("中文😀(x)", 4, 6)
        check("f(')')", 1, 5, language: .python)
        check("f(')')", 4, nil, language: .python)
        check("(/* ) */x)", 0, 9, language: .javascript)
        check("(-- )\nx)", 0, 7, language: .sql)
        check("", 0, nil)
        check("(", 1, nil)
        print("Bracket matching tests passed")
    }
}
