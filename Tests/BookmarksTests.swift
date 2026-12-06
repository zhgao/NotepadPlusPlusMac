import Foundation

@main struct Tests {
    static func main() throws {
        var marks = Bookmarks(); marks.toggle(1); marks.toggle(3)
        precondition(marks.next(after: 1, backwards: false) == 3 && marks.next(after: 3, backwards: false) == 1)
        precondition(marks.next(after: 1, backwards: true) == 3)
        marks.apply(old: "a\nb\nc\nd", range: NSRange(location: 0, length: 0), replacement: "new\n")
        precondition(marks.lines == [2, 4])
        marks.apply(old: "new\na\nb\nc\nd", range: NSRange(location: 0, length: 4), replacement: "")
        precondition(marks.lines == [1, 3])
        marks.apply(old: "a\nb\nc\nd", range: NSRange(location: 0, length: 6), replacement: "  a\n  b\n  c\n")
        precondition(marks.lines == [1, 3])
        var selected = Bookmarks()
        selected.toggle(0); selected.toggle(2)
        let mixed = "一\r\ntwo\n三"
        precondition(selected.copiedLines(in: mixed) == "一\r\n三")
        selected.invert(in: mixed)
        precondition(selected.lines == [1] && selected.copiedLines(in: mixed) == "two\n")
        selected.invert(in: mixed)
        precondition(selected.lines == [0, 2])
        selected.invert(in: "")
        precondition(selected.lines.isEmpty)
        selected.invert(in: "a\r")
        precondition(selected.lines == [0, 1])
        precondition(selected.copiedLines(in: "a\r") == "a\r")
        let marked = try Bookmarks.matchingLines(in: "a\r\nb\nc", query: "a\\r\\nb", options: SearchOptions(regex: true), cancellation: SearchCancellation())
        precondition(marked == [0, 1])
        let zeroLines = try Bookmarks.matchingLines(in: "a\n", query: "$", options: SearchOptions(regex: true), cancellation: SearchCancellation())
        precondition(zeroLines.contains(1))
        selected.add(lines: [0, 0, 1])
        precondition(selected.lines == [0, 1])
        var samples = [""]
        for _ in 0..<4 { samples += samples.flatMap { prefix in ["a", "\r", "\n"].map { prefix + $0 } } }
        for sample in Set(samples) {
            let length = (sample as NSString).length, lineCount = TextMetrics(sample).starts.count
            for start in 0...length { for end in start...length { for replacement in ["", "x", "\r", "\n", "\r\n"] {
                var expected = Bookmarks(); for line in 0..<lineCount { expected.toggle(line) }
                var actual = expected
                let range = NSRange(location: start, length: end - start)
                expected.remap(old: sample, range: range, replacement: replacement)
                actual.apply(old: sample, range: range, replacement: replacement)
                precondition(actual.positions == expected.positions, "Bookmark mapping differs for \(sample.debugDescription), \(range), \(replacement.debugDescription)")
            } } }
        }
        print("Bookmark model tests passed")
    }
}
