import Foundation
@main struct Tests {
    static func main() {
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
        print("Cross-document navigation tests passed")
    }
}
