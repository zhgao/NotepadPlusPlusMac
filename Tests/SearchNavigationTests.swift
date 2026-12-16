import Foundation

@main struct Tests {
    static func main() throws {
        let source = "aAa 😀 中 aaa\r\nab ab\n"
        let options = SearchOptions(regex: true)
        for term in ["a", "aa", "a*", "a|(?=b)", "(?=.)", "(?<=a)b", "^|$", "\\b", "中|😀", "missing"] {
            let matches = try SearchEngine.matches(source, query: term, options: options)
            for location in 0...source.utf16.count {
                for length in 0...min(2, source.utf16.count - location) {
                    let selection = NSRange(location: location, length: length)
                    for zero in [nil, length == 0 ? selection : nil] {
                        for limit in [1, 250_000] {
                            let result = try SearchEngine.navigation(source, query: term, options: options, selection: selection,
                                                                     lastZero: zero, cancellation: SearchCancellation(), limit: limit)
                            precondition(result.count == matches.count)
                            for backwards in [false, true] {
                                let expected = SearchEngine.next(matches, selection: selection, backwards: backwards, lastZero: zero)
                                precondition(result.next(selection: selection, backwards: backwards, lastZero: zero) == expected,
                                             "\(term) \(selection) \(backwards)")
                            }
                        }
                    }
                }
            }
        }
        let token = SearchCancellation()
        token.cancel()
        do {
            _ = try SearchEngine.navigation(source, query: "a", options: options, selection: .init(location: 0, length: 0), lastZero: nil, cancellation: token)
            preconditionFailure()
        } catch is CancellationError {}
        let dense = try SearchEngine.navigation(String(repeating: "a", count: 300_000), query: "a", options: options,
                                                selection: NSRange(location: 200_000, length: 1), lastZero: nil, cancellation: SearchCancellation())
        precondition(dense.count == 300_000 && dense.ranges.count <= 4 && !dense.reusable)
        print("Navigation agrees with full enumeration for both directions, zero-width and bounded results")
    }
}
