import Foundation
@main struct Tests {
    static func main() throws {
        let one = NSRange(location: 1, length: 2), two = NSRange(location: 5, length: 2)
        let matches = [[one], [], [two]]
        let forward = OpenDocumentSearch.next(matches, current: 0, selection: one, backwards: false, lastZero: nil)!
        precondition(forward.document == 2 && forward.range == two)
        let backward = OpenDocumentSearch.next(matches, current: 0, selection: one, backwards: true, lastZero: nil)!
        precondition(backward.document == 2 && backward.range == two)
        let wrap = OpenDocumentSearch.next(matches, current: 2, selection: two, backwards: false, lastZero: nil)!
        precondition(wrap.document == 0)
        let zero = NSRange(location: 0, length: 0)
        let nextZero = OpenDocumentSearch.next([[zero], [zero]], current: 0, selection: zero, backwards: false, lastZero: zero)!
        precondition(nextZero.document == 1)
        precondition(OpenDocumentSearch.next([[], []], current: 0, selection: zero, backwards: false, lastZero: nil) == nil)
        let texts = ["a aa a", "", "aa a"]
        for query in ["a", "(?=a)", "z"] {
            let options = SearchOptions(regex: true)
            let full = try texts.map { try SearchEngine.matches($0, query: query, options: options).map(\.range) }
            for current in texts.indices {
                for position in 0...(texts[current] as NSString).length {
                    for backwards in [false, true] {
                        let selection = NSRange(location: position, length: 0)
                        let scan = try OpenDocumentSearch.scan(texts, query: query, options: options, current: current, selection: selection, backwards: backwards, lastZero: selection, cancellation: SearchCancellation())
                        let expected = OpenDocumentSearch.next(full, current: current, selection: selection, backwards: backwards, lastZero: selection)
                        let actual = OpenDocumentSearch.next(scan.matches, current: current, selection: selection, backwards: backwards, lastZero: selection)
                        precondition(expected?.document == actual?.document && expected?.range == actual?.range)
                        precondition(scan.total == full.reduce(0) { $0 + $1.count })
                        precondition(scan.matches.allSatisfy { $0.count <= 3 })
                    }
                }
            }
        }
        let dense = try OpenDocumentSearch.scan([String(repeating: "a", count: 100_000)], query: "a", options: SearchOptions(), current: 0, selection: NSRange(location: 0, length: 0), backwards: false, lastZero: nil, cancellation: SearchCancellation())
        precondition(dense.total == 100_000 && dense.matches[0].count <= 3)
        print("Cross-document navigation and bounded result retention tests passed")
    }
}
