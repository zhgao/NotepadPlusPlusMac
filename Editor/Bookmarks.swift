import Foundation

// Line numbers are zero-based and belong to one document.
struct Bookmarks {
    var positions: [UUID: Int] = [:]
    var lines: Set<Int> { Set(positions.values) }
    mutating func toggle(_ line: Int) {
        let matches = positions.filter { $0.value == line }.map(\.key)
        if matches.isEmpty { positions[UUID()] = line } else { for id in matches { positions.removeValue(forKey: id) } }
    }
    mutating func add(lines newLines: Set<Int>) {
        let existing = lines
        for line in newLines where !existing.contains(line) { positions[UUID()] = line }
    }
    static func matchingLines(in text: String, query: String, options: SearchOptions, cancellation: SearchCancellation) throws -> Set<Int> {
        let expression = try SearchEngine.expression(query, options: options)
        let metrics = TextMetrics(text)
        var lines: Set<Int> = []
        expression.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            if cancellation.isCancelled { stop.pointee = true; return }
            guard let match else { return }
            let start = metrics.lineNumber(at: match.range.location) - 1
            let end = metrics.lineNumber(at: match.range.length == 0 ? match.range.location : NSMaxRange(match.range) - 1) - 1
            lines.formUnion(start...end)
        }
        return lines
    }
    func copiedLines(in string: String) -> String {
        let text = string as NSString
        let starts = TextMetrics(string).starts
        return lines.sorted().compactMap { line -> String? in
            guard starts.indices.contains(line) else { return nil }
            let end = line + 1 < starts.count ? starts[line + 1] : text.length
            return text.substring(with: NSRange(location: starts[line], length: end - starts[line]))
        }.joined()
    }
    mutating func invert(in string: String) {
        let marked = lines
        var inverted: [UUID: Int] = [:]
        for line in TextMetrics(string).starts.indices where !marked.contains(line) {
            inverted[UUID()] = line
        }
        positions = inverted
    }
    func next(after line: Int, backwards: Bool) -> Int? {
        guard !lines.isEmpty else { return nil }
        let sorted = lines.sorted()
        return backwards ? (sorted.last(where: { $0 < line }) ?? sorted.last) : (sorted.first(where: { $0 > line }) ?? sorted.first)
    }
    mutating func apply(old: String, range: NSRange, replacement: String) {
        guard !lines.isEmpty else { return }
        let text = old as NSString
        guard range.location != NSNotFound, range.location <= text.length, range.length <= text.length - range.location else { return }
        let newline = CharacterSet(charactersIn: "\r\n")
        let removedHasNewline = text.rangeOfCharacter(from: newline, options: [], range: range).location != NSNotFound
        let insertedHasNewline = replacement.rangeOfCharacter(from: newline) != nil
        // Changing text between a CR and LF can split or create a CRLF pair.
        let touchesCRLFBoundary = range.location > 0 && NSMaxRange(range) < text.length && text.character(at: range.location - 1) == 13 && text.character(at: NSMaxRange(range)) == 10
        guard removedHasNewline || insertedHasNewline || touchesCRLFBoundary else { return }
        remap(old: old, range: range, replacement: replacement)
    }
    mutating func apply(old: String, changes: [MultiSelection.Change], result: String) {
        guard !positions.isEmpty else { return }
        let before = TextMetrics(old), after = TextMetrics(result)
        let replacementMetrics = changes.map { TextMetrics($0.replacement) }
        var deltas = [0]
        for change in changes { deltas.append(deltas.last! + change.replacement.utf16.count - change.range.length) }
        for (id, line) in positions {
            guard before.starts.indices.contains(line) else { positions.removeValue(forKey: id); continue }
            let offset = before.starts[line]
            var low = 0, high = changes.count
            while low < high { let mid = low + (high - low) / 2; if changes[mid].range.location <= offset { low = mid + 1 } else { high = mid } }
            let index = low - 1, target: Int
            if index >= 0 && offset < NSMaxRange(changes[index].range) {
                let relative = min(max(0, line - (before.lineNumber(at: changes[index].range.location) - 1)), replacementMetrics[index].starts.count - 1)
                target = changes[index].range.location + deltas[index] + replacementMetrics[index].starts[relative]
            } else { target = offset + deltas[low] }
            positions[id] = after.lineNumber(at: target) - 1
        }
    }

    // Kept separate so tests can compare the fast path against the full mapping.
    mutating func remap(old: String, range: NSRange, replacement: String) {
        let text = old as NSString
        let before = TextMetrics(old), result = text.replacingCharacters(in: range, with: replacement), after = TextMetrics(result)
        let first = before.lineNumber(at: range.location) - 1, replacementMetrics = TextMetrics(replacement)
        let replacementLines = replacementMetrics.starts.count - 1
        let delta = (replacement as NSString).length - range.length
        for (id, line) in positions {
            guard before.starts.indices.contains(line) else { positions.removeValue(forKey: id); continue }
            let offset = before.starts[line]
            let target: Int
            if offset < range.location { target = offset }
            else if offset >= NSMaxRange(range) { target = offset + delta }
            else {
                let relative = min(max(0, line - first), replacementLines)
                let replacementStart = replacementMetrics.starts[relative]
                target = range.location + replacementStart
            }
            positions[id] = after.lineNumber(at: target) - 1
        }
    }
}
