import Foundation
@main struct Tests {
    static func main() throws {
        func edit(_ source: String, marks: Set<Int>, operation: BookmarkLineOperations.Operation) throws -> (String, BookmarkLineOperations.Prepared) {
            let result = try BookmarkLineOperations.prepare(source, bookmarkedLines: marks, selection: NSRange(location: (source as NSString).length, length: 0), operation: operation)
            return (result.plan.map { (source as NSString).replacingCharacters(in: $0.range, with: $0.replacement) } ?? source, result)
        }
        for eol in ["\n", "\r\n", "\r"] {
            let source = ["a", "b", "c", "d"].joined(separator: eol)
            let copied = try edit(source, marks: [0, 2], operation: .copy)
            precondition(copied.0 == source && copied.1.copiedText == "a" + eol + "c" + eol)
            let removed = try edit(source, marks: [1, 3], operation: .removeMarked)
            precondition(removed.0 == "a" + eol + "c" + eol && removed.1.removedLines == [1, 3])
            let kept = try edit(source, marks: [1, 3], operation: .removeUnmarked)
            precondition(kept.0 == "b" + eol + "d")
            let pasted = try edit(source, marks: [1, 3], operation: .paste("X"))
            precondition(pasted.0 == ["a", "X", "c", "X"].joined(separator: eol))
        }
        let mixed = try edit("a\r\nb\nc\rd", marks: [1, 3], operation: .paste("X\nY"))
        precondition(mixed.0 == "a\r\nX\nY\nc\rX\nY" && mixed.1.bookmarkLineUpdates == [1: 1, 3: 4])
        let cut = try edit("😀\n中文\né", marks: [0, 2], operation: .cut)
        precondition(cut.0 == "中文\n" && cut.1.copiedText == "😀\né")
        let adjacent = try edit("a\nb\nc\nd", marks: [1, 2], operation: .removeMarked)
        precondition(adjacent.0 == "a\nd" && adjacent.1.plan!.changes.count == 1)
        let emptyLast = try edit("a\n", marks: [1], operation: .removeMarked)
        precondition(emptyLast.0 == "a\n" && emptyLast.1.removedLines == [1] && emptyLast.1.plan!.changes.isEmpty)
        let noMarks = try edit("a\nb", marks: [], operation: .removeUnmarked)
        precondition(noMarks.0.isEmpty)
        let invalidMarks = try edit("a", marks: [-1, 100], operation: .removeMarked)
        precondition(invalidMarks.0 == "a" && invalidMarks.1.plan == nil)
        let emptyPaste = try edit("a\nb", marks: [0, 1], operation: .paste(""))
        precondition(emptyPaste.0 == "\n")
        let cancelled = SearchCancellation(); cancelled.cancel()
        do { _ = try BookmarkLineOperations.prepare("abc", bookmarkedLines: [0], selection: NSRange(location: 0, length: 0), operation: .copy, cancellation: cancelled); preconditionFailure() } catch ColumnEditor.Failure.cancelled {}
        do { _ = try BookmarkLineOperations.prepare("a\nb", bookmarkedLines: [0, 1], selection: NSRange(location: 0, length: 0), operation: .paste("XX"), maxInsertedUnits: 3); preconditionFailure() } catch ColumnEditor.Failure.tooLarge {}
        let dense = try edit(String(repeating: "x\n", count: 3000), marks: Set(stride(from: 0, to: 3000, by: 2)), operation: .removeMarked)
        precondition(dense.0 == String(repeating: "x\n", count: 1500))
        print("Copy/cut, delete/keep, same-content multiline paste, mixed EOLs, Unicode, empty final lines, bounds and cancellation passed")
    }
}
