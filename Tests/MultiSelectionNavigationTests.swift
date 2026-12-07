import Foundation
@main struct Tests {
    static func main() {
        let text = "abcd\nx\n1234\nzzzz"
        let carets = [MultiSelection.Selection(NSRange(location: 3, length: 0)), .init(NSRange(location: 15, length: 0))]
        let first = MultiSelection.moving(text, selections: carets, movement: .down, extend: false, tabWidth: 4)!
        precondition(first.map(\.range.location) == [6, 15] && first[0].preferredColumn == 3)
        let second = MultiSelection.moving(text, selections: first, movement: .down, extend: false, tabWidth: 4)!
        precondition(second.map(\.range.location) == [10, 15])
        let source = "abcd efgh"
        let initial = [MultiSelection.Selection(NSRange(location: 2, length: 0)), .init(NSRange(location: 7, length: 0))]
        let left = MultiSelection.moving(source, selections: initial, movement: .left, extend: true, tabWidth: 4)!
        precondition(left.map(\.range) == [NSRange(location: 1, length: 1), NSRange(location: 6, length: 1)])
        let right = MultiSelection.moving(source, selections: left, movement: .right, extend: true, tabWidth: 4)!
        precondition(right.map(\.range) == initial.map(\.range))
        let merged = MultiSelection.moving(source, selections: initial, movement: .documentStart, extend: true, tabWidth: 4)!
        precondition(merged.count == 1 && merged[0].anchor == 7 && merged[0].head == 0)
        let shrunk = MultiSelection.moving(source, selections: merged, movement: .right, extend: true, tabWidth: 4)!
        precondition(shrunk[0].range == NSRange(location: 1, length: 6))
        let unicode = MultiSelection.moving("😀x", selections: [.init(NSRange(location: 2, length: 0))], movement: .left, extend: true, tabWidth: 4)!
        precondition(unicode[0].range == NSRange(location: 0, length: 2))
        let tabs = "\tx\n\ty"
        let old = MultiSelection.rectangle(tabs, firstLine: 0, lastLine: 1, columns: 2..<3, tabWidth: 4)
        precondition(old[0].prefix == 2 && old[0].suffix == 1)
        let current = MultiSelection.retargetColumns(tabs, selections: old, tabWidth: 2)
        precondition(current.map(\.range) == [NSRange(location: 1, length: 1), NSRange(location: 4, length: 1)] && current[0].prefix == 0 && current[0].suffix == 0)
        let plan = MultiSelection.replacing(tabs, selections: current, values: ["Z", "Z"])!
        precondition((tabs as NSString).replacingCharacters(in: plan.range, with: plan.replacement) == "\tZ\n\tZ")
        let overlap = MultiSelection.deletingWords("alpha beta", selections: [.init(NSRange(location: 3, length: 0)), .init(NSRange(location: 5, length: 0))], backwards: true, wordBoundary: { _, _ in 0 })!
        precondition(("alpha beta" as NSString).replacingCharacters(in: overlap.range, with: overlap.replacement) == " beta" && overlap.selections.count == 1)
        print("Preferred columns, Shift anchors, reversed merged selections, Unicode and column-width retargeting passed")
    }
}
