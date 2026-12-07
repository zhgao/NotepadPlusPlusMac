import Foundation
@main struct Tests {
    static func applied(_ text: String, _ plan: MultiSelection.Plan) -> String { (text as NSString).replacingCharacters(in: plan.range, with: plan.replacement) }
    static func main() {
        let ranges = [MultiSelection.Selection(NSRange(location: 0, length: 3)), MultiSelection.Selection(NSRange(location: 8, length: 3))]
        let source = "red one red two"
        let replace = MultiSelection.replacing(source, selections: ranges, values: ["blue", "blue"])!
        precondition(applied(source, replace) == "blue one blue two")
        precondition(replace.selections.map(\.range) == [NSRange(location: 4, length: 0), NSRange(location: 13, length: 0)])
        let next = MultiSelection.replacing(applied(source, replace), selections: replace.selections, values: ["!", "!"])!
        precondition(applied(applied(source, replace), next) == "blue! one blue! two")
        let adjacent = MultiSelection.normalize([.init(NSRange(location: 0, length: 1)), .init(NSRange(location: 1, length: 1))], length: 2)!
        precondition(adjacent.count == 2)
        precondition(applied("aa", MultiSelection.replacing("aa", selections: adjacent, values: ["bb", "bb"])!) == "bbbb")
        let unicode = "😀\ne\u{301}\n"
        let deleted = MultiSelection.deleting(unicode, selections: [.init(NSRange(location: 2, length: 0)), .init(NSRange(location: 5, length: 0))], backwards: true)!
        precondition(applied(unicode, deleted) == "\n\n")
        let columns = MultiSelection.rectangle("abcd\nxy\n\tZ", firstLine: 0, lastLine: 2, columns: 2..<3, tabWidth: 4)
        let rectangle = MultiSelection.replacing("abcd\nxy\n\tZ", selections: columns, values: ["!", "!", "!"])!
        precondition(applied("abcd\nxy\n\tZ", rectangle) == "ab!d\nxy!\n  ! Z")
        let virtual = MultiSelection.rectangle("a\nb", firstLine: 0, lastLine: 1, columns: 4..<4, tabWidth: 4)
        precondition(applied("a\nb", MultiSelection.replacing("a\nb", selections: virtual, values: ["X", "X"])!) == "a   X\nb   X")
        let insideTab = MultiSelection.rectangle("\tx\n\ty", firstLine: 0, lastLine: 1, columns: 2..<2, tabWidth: 4)
        precondition(applied("\tx\n\ty", MultiSelection.deleting("\tx\n\ty", selections: insideTab, backwards: true)!) == "   x\n   y")
        let indented = MultiSelection.indent(source, selections: ranges, remove: false, settings: IndentationSettings(width: 2, useSpaces: true))!
        precondition(applied(source, indented) == "  red one red two")
        let unindented = MultiSelection.indent(applied(source, indented), selections: indented.selections, remove: true, settings: IndentationSettings(width: 2, useSpaces: true))!
        precondition(applied(applied(source, indented), unindented) == source)
        let invalid = MultiSelection.replacing("x", selections: [.init(NSRange(location: 4, length: 0))], values: ["x"])
        precondition(invalid == nil)
        let dense = String(repeating: "a ", count: 1_000)
        let denseSelections = (0..<1_000).map { MultiSelection.Selection(NSRange(location: $0 * 2, length: 1)) }
        let densePlan = MultiSelection.replacing(dense, selections: denseSelections, values: Array(repeating: "bb", count: 1_000))!
        precondition(applied(dense, densePlan) == String(repeating: "bb ", count: 1_000) && densePlan.selections.count == 1_000)
        print("Multiple replacements, repeated carets, Unicode deletion, tab fragments, virtual columns and deduplicated indentation passed")
    }
}
