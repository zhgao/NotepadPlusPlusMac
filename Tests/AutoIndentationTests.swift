import Foundation
@main struct Tests {
    static func main() {
        func check(_ text: String, at offset: Int, enabled: Bool = true, _ expected: String) {
            precondition(AutoIndentation.insertion(in: text as NSString, at: offset, enabled: enabled) == expected)
        }
        check("  a\r\nb", at: 3, "\r\n  ")
        check("\ta\rb", at: 2, "\r\t")
        check("  中文", at: 4, "\n  ")
        check("a\r\n  b", at: 6, "\r\n  ")
        check("    x", at: 2, "\n  ")
        check("", at: 0, "\n")
        check("  a\n", at: 3, enabled: false, "\n")
        print("Automatic indentation tests passed")
    }
}
