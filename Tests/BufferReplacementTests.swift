import Foundation
@main struct Tests {
    static func main() throws {
        let first = UUID(), second = UUID(), locked = UUID()
        let documents = [BufferReplacement.Document(id: first, text: "😀 id=12\r\nid=34", editable: true), BufferReplacement.Document(id: second, text: "id=77", editable: true), BufferReplacement.Document(id: locked, text: "id=99", editable: false)]
        let plan = try BufferReplacement.prepare(documents, query: "id=(\\d+)", replacement: "value:$1", options: SearchOptions(regex: true), cancellation: SearchCancellation())
        precondition(plan.edits.count == 2 && plan.count == 3 && plan.skippedReadOnly == 1)
        precondition(plan.edits[0].replacement == "😀 value:12\r\nvalue:34")
        precondition(BufferReplacement.isCurrent(plan, documents: documents.reversed()))
        var changed = documents
        changed[1] = BufferReplacement.Document(id: second, text: "changed", editable: true)
        precondition(!BufferReplacement.isCurrent(plan, documents: changed))
        changed = documents; changed[2] = BufferReplacement.Document(id: locked, text: "id=99", editable: true)
        precondition(!BufferReplacement.isCurrent(plan, documents: changed))
        precondition(!BufferReplacement.isCurrent(plan, documents: Array(documents.dropLast())))
        let literal = try BufferReplacement.prepare(documents, query: "id=", replacement: "$1\\x", options: SearchOptions(), cancellation: SearchCancellation())
        precondition(literal.edits[0].replacement == "😀 $1\\x12\r\n$1\\x34")
        let noop = try BufferReplacement.prepare(documents, query: "id", replacement: "id", options: SearchOptions(), cancellation: SearchCancellation())
        precondition(noop.edits.isEmpty)
        let large = String(repeating: "id ", count: 10_000)
        let dense = try BufferReplacement.prepare([BufferReplacement.Document(id: first, text: large, editable: true)], query: "id", replacement: "value", options: SearchOptions(wholeWord: true), cancellation: SearchCancellation())
        precondition(dense.count == 10_000 && dense.edits[0].replacement == String(repeating: "value ", count: 10_000))
        let zero = try BufferReplacement.prepare([BufferReplacement.Document(id: first, text: "a\nb", editable: true)], query: "^", replacement: ">", options: SearchOptions(regex: true), cancellation: SearchCancellation())
        let expected = try SearchEngine.replaceAll("a\nb", query: "^", replacement: ">", options: SearchOptions(regex: true))
        precondition(zero.edits[0].replacement == expected.0 && zero.count == expected.1)
        let cancellation = SearchCancellation(); cancellation.cancel()
        do {
            _ = try BufferReplacement.prepare(documents, query: "id", replacement: "x", options: SearchOptions(), cancellation: cancellation)
            preconditionFailure("Cancelled preparation completed")
        } catch BufferReplacement.PreparationError.cancelled {}
        do { _ = try BufferReplacement.prepare(documents, query: "(", replacement: "x", options: SearchOptions(regex: true), cancellation: SearchCancellation()); preconditionFailure("Invalid regex accepted") } catch {}
        print("Cross-buffer replacement plans, capture groups, literal escaping, read-only skipping, stale snapshots and cancellation passed")
    }
}
