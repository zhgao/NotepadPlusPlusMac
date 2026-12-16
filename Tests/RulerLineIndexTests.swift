import Foundation

@main struct RulerLineIndexTests {
    static func main() {
        func check(_ pending: PendingRulerEdits, _ text: NSString) {
            guard let index = pending.index(in: text) else { fatalError("missing local index") }
            let full = TextMetrics(text as String)
            precondition(index.length == full.length && index.count == full.starts.count)
            for i in full.starts.indices { precondition(index[i] == full.starts[i]) }
            for offset in 0...full.length { precondition(index.row(at: offset) == full.lineNumber(at: offset) - 1) }
        }

        for source in ["", "\r", "\n", "\r\n", "\r\n\r\n", "a\rb\nc\r\nd", "中\n文\r\n", "a\nb\nc\nd\n"] {
            let original = TextMetrics(source)
            for start in 0...original.length {
                for end in start...original.length {
                    for insert in ["", "\n", "\r", "\r\n", "🙂", "A\rB\nC\r\n"] {
                        let text = NSMutableString(string: source)
                        var pending = PendingRulerEdits(original)
                        func edit(_ range: NSRange, _ value: String) {
                            let n = value.utf16.count
                            text.replaceCharacters(in: range, with: value)
                            precondition(pending.record(NSRange(location: range.location, length: n), delta: n - range.length))
                            check(pending, text)
                        }
                        edit(NSRange(location: start, length: end - start), insert)
                        edit(NSRange(location: 0, length: 0), "头\r")
                        edit(NSRange(location: text.length, length: 0), "\n尾")
                        edit(NSRange(location: 0, length: 2), "")
                    }
                }
            }
        }
        let long = String(repeating: "a", count: 10000)
        var pending = PendingRulerEdits(TextMetrics(long))
        precondition(pending.record(NSRange(location: 1, length: 1), delta: 0))
        precondition(pending.index(in: long as NSString) == nil)
        precondition(pending.index(in: "short") == nil)
    }
}
