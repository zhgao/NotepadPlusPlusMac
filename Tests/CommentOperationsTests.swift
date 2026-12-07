import Foundation
@main struct Tests {
    static func output(_ text: String, _ edit: LineOperations.Edit?) -> String {
        guard let edit else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }
    static func main() {
        let source = "  SELECT 中文\r\n\t-- existing\r\nlast"
        let selection = NSRange(location: 0, length: (source as NSString).range(of: "last").location)
        let add = CommentOperations.lines(source, selection: selection, language: .sql, action: .add)!
        let commented = output(source, add)
        precondition(commented == "  -- SELECT 中文\r\n\t-- existing\r\nlast")
        precondition(CommentOperations.lines(commented, selection: add.selection, language: .sql, action: .add) == nil)
        let toggle = CommentOperations.lines(source, selection: selection, language: .sql, action: .toggle)!
        precondition(output(source, toggle) == "  -- SELECT 中文\r\n\texisting\r\nlast")
        let original = "\tprint(\"😀\")\r\n  return value"
        let full = NSRange(location: 0, length: (original as NSString).length)
        let commentedPython = CommentOperations.lines(original, selection: full, language: .python, action: .add)!
        let python = output(original, commentedPython)
        let uncommentedPython = CommentOperations.lines(python, selection: commentedPython.selection, language: .python, action: .remove)!
        precondition(output(python, uncommentedPython) == original && uncommentedPython.selection == full)
        let caret = CommentOperations.lines("  x", selection: NSRange(location: 2, length: 0), language: .swift, action: .toggle)!
        precondition(output("  x", caret) == "  // x" && caret.selection == NSRange(location: 5, length: 0))
        precondition(CommentOperations.lines("", selection: NSRange(location: 0, length: 0), language: .cpp, action: .add)?.replacement == "// ")
        precondition(CommentOperations.lines("x", selection: NSRange(location: NSNotFound, length: 0), language: .sql, action: .add) == nil)
        precondition(CommentOperations.lines("{}", selection: NSRange(location: 0, length: 2), language: .json, action: .add) == nil)
        let block = CommentOperations.block("value", selection: NSRange(location: 0, length: 5), language: .sql, remove: false)!
        precondition(block.replacement == "/*value*/" && block.selection == NSRange(location: 2, length: 5))
        let remove = CommentOperations.block(block.replacement, selection: block.selection, language: .sql, remove: true)!
        precondition(remove.replacement == "value" && remove.selection == NSRange(location: 0, length: 5))
        let nested = "/* outer /* inner */ tail */"
        let unnest = CommentOperations.block(nested, selection: NSRange(location: 15, length: 0), language: .swift, remove: true)!
        precondition(output(nested, unnest) == " outer /* inner */ tail ")
        precondition(CommentOperations.block("\"/*not comment*/\"", selection: NSRange(location: 5, length: 0), language: .c, remove: true) == nil)
        precondition(CommentOperations.block("/* unclosed", selection: NSRange(location: 5, length: 0), language: .sql, remove: true) == nil)
        let fallback = CommentOperations.block("x\ny", selection: NSRange(location: 0, length: 3), language: .python, remove: false)!
        precondition(fallback.replacement == "# x\n# y")
        print("Line and block comments, selection, Unicode and nested comments passed")
    }
}
