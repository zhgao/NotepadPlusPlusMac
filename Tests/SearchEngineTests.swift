import Foundation

@main struct Tests {
    static func main() throws {
        let text = "中文 Cat cat catalog\nCAT 123"
        let literal = SearchOptions(regex: false, caseSensitive: false, wholeWord: true)
        let matches = try SearchEngine.matches(text, query: "cat", options: literal)
        precondition(matches.count == 3)
        let ns = text as NSString
        precondition(matches.map { ns.substring(with: $0.range) } == ["Cat", "cat", "CAT"])
        let selection = matches[0].range
        precondition(SearchEngine.next(matches, selection: selection, backwards: false, lastZero: nil) == matches[1].range)
        precondition(SearchEngine.next(matches, selection: selection, backwards: true, lastZero: nil) == matches[2].range)
        let options = SearchOptions(regex: true, caseSensitive: true, wholeWord: false)
        let (result, count) = try SearchEngine.replaceAll("id=12 id=34", query: "id=(\\d+)", replacement: "value:$1", options: options)
        precondition(count == 2 && result == "value:12 value:34")
        let (literalResult, _) = try SearchEngine.replaceAll("a a", query: "a", replacement: "$1\\x", options: literal)
        precondition(literalResult == "$1\\x $1\\x")
        let zero = try SearchEngine.matches("ab", query: "(?=.)", options: options)
        precondition(zero.count == 2)
        precondition(SearchEngine.next(zero, selection: zero[0].range, backwards: false, lastZero: zero[0].range) == zero[1].range)
        do { _ = try SearchEngine.matches("x", query: "(", options: options); fatalError("Invalid regex accepted") } catch {}
        do { _ = try SearchEngine.matches("x", query: "", options: literal); fatalError("Empty query accepted") } catch {}
        print("Search engine tests passed")
    }
}
