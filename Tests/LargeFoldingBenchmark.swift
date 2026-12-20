import Foundation

@main struct LargeFoldingBenchmark {
    static func main() {
        let unit = "BEGIN\r\nIF ok THEN\r\nSELECT 'END IF;🙂';\r\nEND IF;\r\nEND;\r\n"
        let count = App.foldLimit / unit.utf16.count
        let source = String(repeating: unit, count: count)
        var times = [Double]()
        for _ in 0..<5 {
            let begin = ProcessInfo.processInfo.systemUptime
            let cancellation = SearchCancellation()
            let tokens = SyntaxHighlighter.tokens(in: source, language: .sql, foldOnly: true, cancellation: cancellation)
            let blocks = FoldBlock.parse(source, language: .sql, tokens: tokens, cancellation: cancellation)
            times.append((ProcessInfo.processInfo.systemUptime - begin) * 1000)
            precondition(blocks.count == count * 2)
            for (index, block) in blocks.enumerated() {
                let start = index / 2 * 5
                precondition(block.line == start + index % 2 && block.last == start + 4 - index % 2)
                precondition(block.level == 1 + index % 2)
            }
        }
        print("UTF16", source.utf16.count, "folds", count * 2, "median parse ms", times.sorted()[2])
    }
}
