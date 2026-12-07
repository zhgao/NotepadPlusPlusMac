import Foundation
@main struct Tests {
    static func apply(_ text: String, _ selections: [MultiSelection.Selection], back: Bool, style: MultiSelection.LineDeletionStyle = .windows) -> (String, MultiSelection.Plan) {
        let plan = MultiSelection.deletingToLineBoundary(text, selections: selections, backwards: back, style: style, tabWidth: 4)!
        return ((text as NSString).replacingCharacters(in: plan.range, with: plan.replacement), plan)
    }
    static func main() {
        for eol in ["\n", "\r\n", "\r"] {
            let text = "abcd" + eol + "efgh"
            let selections = [MultiSelection.Selection(NSRange(location: 2, length: 0)), .init(NSRange(location: 6 + eol.utf16.count, length: 0))]
            precondition(apply(text, selections, back: true).0 == "cd" + eol + "gh")
            precondition(apply(text, selections, back: false).0 == "ab" + eol + "ef")
            let ends = [MultiSelection.Selection(NSRange(location: 4, length: 0)), .init(NSRange(location: (text as NSString).length, length: 0))]
            let stable = apply(text, ends, back: false)
            precondition(stable.0 == text && stable.1.changes.isEmpty)
            precondition(apply(text, ends, back: false, style: .macOS).0 == "abcdefgh")
        }
        let overlapping = [MultiSelection.Selection(NSRange(location: 2, length: 0)), .init(NSRange(location: 4, length: 0))]
        let backward = apply("abcdef", overlapping, back: true)
        precondition(backward.0 == "ef" && backward.1.selections.count == 1)
        precondition(apply("abcdef", overlapping, back: false).0 == "ab")
        var reversed = MultiSelection.Selection(NSRange(location: 1, length: 3)); reversed.anchor = 4; reversed.head = 1
        precondition(apply("abcdef", [reversed], back: true).0 == "bcdef")
        precondition(apply("abcdef", [reversed], back: false).0 == "a")
        precondition(apply("abcdef", [reversed], back: false, style: .macOS).0 == "aef")
        let tabs = "ab\tx\nab\ty"
        let columns = MultiSelection.rectangle(tabs, firstLine: 0, lastLine: 1, columns: 3..<3, tabWidth: 4)
        precondition(apply(tabs, columns, back: true).0 == " x\n y")
        precondition(apply(tabs, columns, back: false).0 == "ab \nab ")
        let rectangle = MultiSelection.rectangle(tabs, firstLine: 0, lastLine: 1, columns: 1..<3, tabWidth: 4)
        precondition(apply(tabs, rectangle, back: true).0 == " x\n y")
        precondition(apply(tabs, rectangle, back: false, style: .macOS).0 == "a x\na y")
        let virtual = MultiSelection.rectangle("a\nb", firstLine: 0, lastLine: 1, columns: 4..<4, tabWidth: 4)
        precondition(apply("a\nb", virtual, back: true).0 == "\n")
        precondition(apply("a\nb", virtual, back: false).0 == "a   \nb   ")
        precondition(apply("", [.init(NSRange(location: 0, length: 0))], back: true).1.changes.isEmpty)
        let unicode = "😀e\u{301}x\n😀e\u{301}y"
        precondition(apply(unicode, [.init(NSRange(location: 4, length: 0)), .init(NSRange(location: 10, length: 0))], back: true).0 == "x\ny")
        let dense = String(repeating: "abcd\n", count: 1000)
        let denseCarets = (0..<1000).map { MultiSelection.Selection(NSRange(location: $0 * 5 + 2, length: 0)) }
        let densePlan = apply(dense, denseCarets, back: false)
        precondition(densePlan.0 == String(repeating: "ab\n", count: 1000) && densePlan.1.changes.count == 1000)
        precondition(MultiSelection.deletingToLineBoundary("x", selections: [.init(NSRange(location: 2, length: 0))], backwards: true, style: .windows, tabWidth: 4) == nil)
        print("Logical boundaries, all EOLs, active caret direction, overlapping deletions, tab fragments, virtual columns and 1000 carets passed")
    }
}
