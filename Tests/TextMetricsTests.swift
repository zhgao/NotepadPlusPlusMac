import Foundation

@main struct Tests {
    static func main() {
        let sample = "中😀\r\nA\rB\n"
        let ns = sample as NSString, metrics = TextMetrics(sample)
        precondition(metrics.starts == [0, 5, 7, 9])
        precondition(metrics.lineEnding == "混合换行" && metrics.length == ns.length)
        let first = metrics.position(in: ns, offset: 3); precondition(first.line == 1 && first.column == 3)
        let second = metrics.position(in: ns, offset: 5); precondition(second.line == 2 && second.column == 1)
        let last = metrics.position(in: ns, offset: ns.length); precondition(last.line == 4 && last.column == 1)
        precondition(metrics.lineNumber(at: 5) == 2 && metrics.lineNumber(at: ns.length) == 4)
        precondition(TextMetrics("").starts == [0])
        precondition(TextMetrics("a\r\nb").lineEnding == LineEnding.windows.rawValue)
        precondition(TextMetrics("a\rb").lineEnding == LineEnding.mac.rawValue)
        precondition(TextMetrics("a\nb").lineEnding == LineEnding.unix.rawValue)
        let long = String(repeating: "line\n", count: 100_000); let indexed = TextMetrics(long)
        precondition(indexed.starts.count == 100_001 && indexed.position(in: long as NSString, offset: (long as NSString).length).line == 100_001)
        print("Text metrics tests passed")
    }
}
