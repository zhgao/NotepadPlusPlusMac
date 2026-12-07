import Foundation
@main struct Tests {
    static func reference(_ positions: [UUID: Int], old: String, changes: [MultiSelection.Change], result: String) -> [UUID: Int] {
        let before = TextMetrics(old), after = TextMetrics(result), replacements = changes.map { TextMetrics($0.replacement) }
        var mapped: [UUID: Int] = [:]
        for (id, line) in positions where before.starts.indices.contains(line) {
            let offset = before.starts[line]
            var delta = 0, target: Int?
            for (i, change) in changes.enumerated() {
                if offset < change.range.location { break }
                if offset < NSMaxRange(change.range) {
                    let relative = min(max(0, line - before.lineNumber(at: change.range.location) + 1), replacements[i].starts.count - 1)
                    target = change.range.location + delta + replacements[i].starts[relative]; break
                }
                delta += change.replacement.utf16.count - change.range.length
            }
            mapped[id] = after.lineNumber(at: target ?? (offset + delta)) - 1
        }
        return mapped
    }
    static func main() {
        var seed: UInt64 = 24
        func next(_ bound: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1; return Int(seed >> 33) % bound }
        for _ in 0..<300 {
            let source = (0..<20).map { _ in ["a", "b", "\r", "\n"][next(4)] }.joined(), text = NSMutableString(string: "")
            var changes: [MultiSelection.Change] = [], cursor = 0
            for _ in 0..<4 where cursor <= source.utf16.count {
                let start = cursor + next(source.utf16.count - cursor + 1), length = next(min(3, source.utf16.count - start) + 1)
                changes.append(.init(range: NSRange(location: start, length: length), replacement: ["", "x", "x\n", "\r", "\n", "\r\n"][next(6)]))
                cursor = start + length + 1
            }
            var offset = 0
            for change in changes { text.append((source as NSString).substring(with: NSRange(location: offset, length: change.range.location - offset))); text.append(change.replacement); offset = NSMaxRange(change.range) }
            text.append((source as NSString).substring(from: offset))
            var marks = Bookmarks(); for line in TextMetrics(source).starts.indices { marks.toggle(line) }
            let expected = reference(marks.positions, old: source, changes: changes, result: text as String)
            marks.apply(old: source, changes: changes, result: text as String)
            precondition(marks.positions == expected)
        }
        let source = String(repeating: "x\n", count: 5000), result = String(repeating: "x\n", count: 2500)
        var marks = Bookmarks(), ids: [UUID] = []
        for line in 0..<5000 { let id = UUID(); ids.append(id); marks.positions[id] = line }
        let changes = stride(from: 0, to: 5000, by: 2).map { MultiSelection.Change(range: NSRange(location: $0 * 2, length: 2), replacement: "") }
        marks.apply(old: source, changes: changes, result: result)
        precondition(marks.positions.count == 5000 && marks.positions[ids[4999]] == 2499 && marks.positions[ids[0]] == 0)
        print("Binary-search bookmark mapping agrees with the linear reference across 300 mixed-EOL batches and 5000 markers")
    }
}
