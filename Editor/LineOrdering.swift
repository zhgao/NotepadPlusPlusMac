import Foundation

enum LineOrdering {
    enum SortMode: Int, CaseIterable {
        case lexical, caseInsensitive, locale, integer, decimalDot, decimalComma, length
        var title: String {
            switch self {
            case .lexical: return "字典序"
            case .caseInsensitive: return "字典序（忽略大小写）"
            case .locale: return "本地区域顺序"
            case .integer: return "整数"
            case .decimalDot: return "小数（点号）"
            case .decimalComma: return "小数（逗号）"
            case .length: return "行长度"
            }
        }
    }
    enum Operation {
        case sort(SortMode, descending: Bool)
        case reverse, randomize, removeDuplicates, removeConsecutiveDuplicates
    }
    struct InvalidNumber: Error { let line: Int }
    private static let decimalExpression = try! NSRegularExpression(pattern: "^[ \\t\\r\\n]*-?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)")
    private struct Row {
        let value: String
        let units: [UInt16]
        let ending: String
    }
    private enum Chunk {
        case text([UInt16])
        case number(negative: Bool, digits: [UInt16], zeros: Int)
        var first: UInt16 {
            switch self {
            case .text(let units): return units[0]
            case .number(let negative, let digits, let zeros): return negative ? 45 : (zeros > 0 ? 48 : (digits.first ?? 48))
            }
        }
        var units: [UInt16] {
            switch self {
            case .text(let units): return units
            case .number(let negative, let digits, let zeros): return (negative ? [45] : []) + Array(repeating: 48, count: zeros) + digits
            }
        }
    }
    private static func compare<T: Comparable>(_ a: [T], _ b: [T]) -> Int {
        if a == b { return 0 }
        return a.lexicographicallyPrecedes(b) ? -1 : 1
    }
    private static func chunks(_ units: [UInt16]) -> [Chunk] {
        func digit(_ position: Int) -> Bool { position < units.count && units[position] >= 48 && units[position] <= 57 }
        var result: [Chunk] = [], position = 0
        while position < units.count {
            let start = position
            let negative = units[position] == 45 && digit(position + 1)
            if digit(position) || negative {
                if negative { position += 1 }
                let digitStart = position
                while digit(position) { position += 1 }
                var significant = digitStart
                while significant < position && units[significant] == 48 { significant += 1 }
                result.append(.number(negative: negative, digits: Array(units[significant..<position]), zeros: significant - digitStart))
            } else {
                position += 1
                while position < units.count && !digit(position) && !(units[position] == 45 && digit(position + 1)) { position += 1 }
                result.append(.text(Array(units[start..<position])))
            }
        }
        return result
    }
    private static func compareIntegers(_ a: [Chunk], _ b: [Chunk]) -> Int {
        for (left, right) in zip(a, b) {
            let order: Int
            switch (left, right) {
            case (.text(let x), .text(let y)): order = compare(x, y)
            case (.number(let xn, let x, let xz), .number(let yn, let y, let yz)):
                if xn != yn { order = xn ? -1 : 1 }
                else if x.count != y.count { order = (x.count < y.count ? -1 : 1) * (xn ? -1 : 1) }
                else {
                    let magnitude = compare(x, y)
                    order = magnitude == 0 ? (xz == yz ? 0 : (xz > yz ? -1 : 1)) : magnitude * (xn ? -1 : 1)
                }
            default: order = left.first == right.first ? compare(left.units, right.units) : (left.first < right.first ? -1 : 1)
            }
            if order != 0 { return order }
        }
        return a.count == b.count ? 0 : (a.count < b.count ? -1 : 1)
    }
    private static func decimal(_ value: String, comma: Bool, line: Int) throws -> Double? {
        // Decimal commands use a numeric prefix; trailing labels remain unchanged.
        let allowed = comma ? " \t\r\n0123456789,-" : " \t\r\n0123456789.-"
        let prefix = String(value.prefix(while: { allowed.contains($0) })).replacingOccurrences(of: ",", with: ".")
        if prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        guard let match = decimalExpression.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)),
              let number = Double((prefix as NSString).substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)), number.isFinite else { throw InvalidNumber(line: line) }
        return number
    }
    static func edit(_ string: String, selection: NSRange, operation: Operation, locale: Locale = .current) throws -> LineOperations.Edit? {
        let text = string as NSString
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location <= text.length, selection.length <= text.length - selection.location else { return nil }
        let range: NSRange
        if selection.length == 0 { range = NSRange(location: 0, length: text.length) }
        else {
            let first = text.lineRange(for: NSRange(location: selection.location, length: 0))
            let last = text.lineRange(for: NSRange(location: NSMaxRange(selection) - 1, length: 0))
            range = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        }
        var rows: [Row] = [], position = range.location
        while position < NSMaxRange(range) {
            var end = 0, contentEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: NSRange(location: position, length: 0))
            let value = text.substring(with: NSRange(location: position, length: contentEnd - position))
            rows.append(Row(value: value, units: Array(value.utf16), ending: text.substring(with: NSRange(location: contentEnd, length: end - contentEnd))))
            guard end > position else { break }
            position = end
        }
        guard rows.count > 1 else { return nil }
        var order = Array(rows.indices)
        switch operation {
        case .reverse: order.reverse()
        case .randomize: order.shuffle()
        case .removeDuplicates:
            var seen: Set<[UInt16]> = []
            order = order.filter { seen.insert(rows[$0].units).inserted }
        case .removeConsecutiveDuplicates:
            order = order.filter { $0 == 0 || rows[$0].units != rows[$0 - 1].units }
        case .sort(let mode, let descending):
            order = try sortedIndices(rows, mode: mode, descending: descending, locale: locale,
                                      firstLine: TextMetrics(string).lineNumber(at: range.location))
        }
        // Keep separator slots in place: moving an unterminated final row cannot join two rows.
        let replacement = order.enumerated().map { index, original in
            rows[original].value + (index == order.count - 1 ? rows.last!.ending : rows[index].ending)
        }.joined()
        guard Array(replacement.utf16) != Array(text.substring(with: range).utf16) else { return nil }
        let resultLength = (replacement as NSString).length
        let resultSelection = selection.length == 0 ? NSRange(location: min(selection.location, range.location + resultLength), length: 0) : NSRange(location: range.location, length: resultLength)
        return LineOperations.Edit(range: range, replacement: replacement, selection: resultSelection)
    }

    private static func sortedIndices(_ rows: [Row], mode: SortMode, descending: Bool,
                                      locale: Locale, firstLine: Int) throws -> [Int] {
        var order = Array(rows.indices)
        let folded = mode == .caseInsensitive ? rows.map { Array($0.value.lowercased().utf16) } : []
        let numbers = mode == .integer ? rows.map { chunks($0.units) } : []
        let decimals = mode == .decimalDot || mode == .decimalComma ? try rows.enumerated().map {
            try decimal($0.element.value, comma: mode == .decimalComma, line: $0.offset + firstLine)
        } : []
        order.sort { left, right in
            let comparison: Int
            switch mode {
            case .lexical: comparison = compare(rows[left].units, rows[right].units)
            case .caseInsensitive: comparison = compare(folded[left], folded[right])
            case .locale: comparison = rows[left].value.compare(rows[right].value, options: [.caseInsensitive, .numeric], locale: locale).rawValue
            case .integer: comparison = compareIntegers(numbers[left], numbers[right])
            case .length:
                let a = rows[left].units.count, b = rows[right].units.count
                comparison = a == b ? 0 : (a < b ? -1 : 1)
            case .decimalDot, .decimalComma:
                switch (decimals[left], decimals[right]) {
                case (nil, nil): comparison = 0
                case (nil, _): comparison = -1
                case (_, nil): comparison = 1
                case (let a?, let b?): comparison = a == b ? 0 : (a < b ? -1 : 1)
                }
            }
            return comparison == 0 ? left < right : (descending ? comparison > 0 : comparison < 0)
        }
        return order
    }

    struct ColumnEdit {
        let plan: MultiSelection.Plan
        let destinations: [Int: Int]
    }

    static func columnEdit(_ string: String, selections: [MultiSelection.Selection], tabWidth: Int,
                           mode: SortMode, descending: Bool, locale: Locale = .current) throws -> ColumnEdit? {
        guard tabWidth > 0, selections.count > 1, let columns = selections.first?.columns,
              columns.lowerBound >= 0, selections.allSatisfy({ $0.columns == columns }) else { return nil }
        let metrics = TextMetrics(string), text = string as NSString
        let first = metrics.lineNumber(at: selections[0].range.location) - 1
        var bodies = [String](), ranges = [MultiSelection.Selection](), keys = [Row]()
        // A zero-width vertical selection compares the remainder of each line.
        let span = columns.isEmpty ? columns.lowerBound..<Int.max : columns
        for (offset, selection) in selections.enumerated() {
            let line = first + offset
            guard metrics.starts.indices.contains(line),
                  metrics.lineNumber(at: selection.range.location) == line + 1 else { return nil }
            let start = metrics.starts[line]
            // A caret after a terminal newline is not a sortable record.
            if start == text.length { break }
            var end = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
            while end > start && [10, 13].contains(text.character(at: end - 1)) { end -= 1 }
            let range = NSRange(location: start, length: end - start)
            let body = text.substring(with: range)
            let key = DisplayColumns.copy(body, columns: span, tabWidth: tabWidth, pad: false)
            bodies.append(body)
            ranges.append(.init(range))
            keys.append(Row(value: key, units: Array(key.utf16), ending: ""))
        }
        let order = try sortedIndices(keys, mode: mode, descending: descending, locale: locale, firstLine: first + 1)
        guard let raw = MultiSelection.replacing(string, selections: ranges, values: order.map { bodies[$0] }),
              !raw.changes.isEmpty else { return nil }
        // setEditingSelections resolves these row positions against the new text.
        var after = raw.selections.map { MultiSelection.Selection($0.range, columns: columns) }
        if ranges.count < selections.count {
            after.append(.init(NSRange(location: text.length, length: 0), columns: columns))
        }
        let plan = MultiSelection.Plan(range: raw.range, replacement: raw.replacement, selections: after,
                                       changes: raw.changes, inverse: raw.inverse)
        var destinations = [Int: Int]()
        for (index, original) in order.enumerated() { destinations[first + original] = first + index }
        return ColumnEdit(plan: plan, destinations: destinations)
    }
}
