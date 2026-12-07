import Foundation

enum MultiSelection {
    struct Selection: Equatable {
        var range: NSRange
        var prefix = 0
        var suffix = 0
        var columns: Range<Int>?
        var anchor: Int?
        var head: Int?
        var preferredColumn: Int?
        init(_ range: NSRange, prefix: Int = 0, suffix: Int = 0, columns: Range<Int>? = nil) {
            self.range = range; self.prefix = prefix; self.suffix = suffix; self.columns = columns
        }
    }
    struct Change { let range: NSRange; let replacement: String }
    struct Plan { let range: NSRange; let replacement: String; let selections: [Selection]; let changes: [Change]; let inverse: [Change] }
    private struct Piece { let range: NSRange; let replacement: String; let caret: Int; let padding: Int }
    static func normalize(_ selections: [Selection], length: Int) -> [Selection]? {
        guard !selections.isEmpty, selections.allSatisfy({ $0.range.location != NSNotFound && $0.range.location >= 0 && $0.range.length >= 0 && $0.range.location <= length && $0.range.length <= length - $0.range.location && $0.prefix >= 0 && $0.suffix >= 0 && ($0.anchor.map { $0 >= 0 && $0 <= length } ?? true) && ($0.head.map { $0 >= 0 && $0 <= length } ?? true) }) else { return nil }
        var result: [Selection] = []
        for selection in selections.sorted(by: { $0.range.location == $1.range.location ? $0.range.length < $1.range.length : $0.range.location < $1.range.location }) {
            if let previous = result.last, NSMaxRange(previous.range) > selection.range.location || (NSMaxRange(previous.range) == selection.range.location && (previous.range.length == 0 || selection.range.length == 0)) {
                if previous == selection { continue }
                var merged = Selection(NSRange(location: previous.range.location, length: max(NSMaxRange(previous.range), NSMaxRange(selection.range)) - previous.range.location))
                let oriented = selection.head != nil ? selection : previous
                if let head = oriented.head, let anchor = oriented.anchor {
                    merged.anchor = head < anchor ? NSMaxRange(merged.range) : merged.range.location
                    merged.head = head < anchor ? merged.range.location : NSMaxRange(merged.range)
                }
                result[result.count - 1] = merged
            } else { result.append(selection) }
        }
        return result
    }
    static func replacing(_ string: String, selections: [Selection], values: [String]) -> Plan? {
        guard selections.count == values.count else { return nil }
        let pieces = zip(selections, values).map { selection, value in
            Piece(range: selection.range, replacement: String(repeating: " ", count: selection.prefix) + value + String(repeating: " ", count: selection.suffix), caret: selection.prefix + value.utf16.count, padding: 0)
        }
        return build(string, pieces: pieces)
    }
    static func deleting(_ string: String, selections: [Selection], backwards: Bool?, tabWidth: Int = 4) -> Plan? {
        let text = string as NSString
        guard normalize(selections, length: text.length) != nil else { return nil }
        let pieces = selections.map { selection -> Piece in
            if selection.columns?.isEmpty == true && selection.range.length > 0 {
                let prefix = max(0, selection.prefix - (backwards == true ? 1 : 0))
                let suffix = max(0, selection.suffix - (backwards == false ? 1 : 0))
                return Piece(range: selection.range, replacement: String(repeating: " ", count: prefix + suffix), caret: prefix, padding: 0)
            }
            if selection.range.length > 0 {
                return Piece(range: selection.range, replacement: String(repeating: " ", count: selection.prefix + selection.suffix), caret: selection.prefix, padding: 0)
            }
            if selection.prefix > 0 {
                return Piece(range: selection.range, replacement: "", caret: 0, padding: backwards == true ? selection.prefix - 1 : selection.prefix)
            }
            var range = selection.range
            if backwards == true && range.location > 0 { range = text.rangeOfComposedCharacterSequence(at: range.location - 1) }
            else if backwards == false && range.location < text.length { range = text.rangeOfComposedCharacterSequence(at: range.location) }
            return Piece(range: range, replacement: "", caret: 0, padding: 0)
        }
        return build(string, pieces: pieces)
    }
    private static func build(_ string: String, pieces: [Piece]) -> Plan? {
        let text = string as NSString
        guard !pieces.isEmpty else { return nil }
        var previousEnd = 0
        for piece in pieces {
            guard piece.range.location != NSNotFound, piece.range.location >= previousEnd, piece.range.length >= 0, piece.range.location <= text.length, piece.range.length <= text.length - piece.range.location else { return nil }
            previousEnd = NSMaxRange(piece.range)
        }
        let range = NSRange(location: pieces[0].range.location, length: NSMaxRange(pieces.last!.range) - pieces[0].range.location)
        let result = NSMutableString(capacity: min(range.length, 64_000))
        var position = range.location
        var delta = 0, selections: [Selection] = [], changes: [Change] = [], inverse: [Change] = []
        for piece in pieces {
            result.append(text.substring(with: NSRange(location: position, length: piece.range.location - position)))
            result.append(piece.replacement)
            position = NSMaxRange(piece.range)
            selections.append(Selection(NSRange(location: piece.range.location + delta + piece.caret, length: 0), prefix: piece.padding))
            if !piece.replacement.utf8.elementsEqual(text.substring(with: piece.range).utf8) {
                changes.append(Change(range: piece.range, replacement: piece.replacement))
                inverse.append(Change(range: NSRange(location: piece.range.location + delta, length: piece.replacement.utf16.count), replacement: text.substring(with: piece.range)))
            }
            delta += piece.replacement.utf16.count - piece.range.length
        }
        guard let normalized = normalize(selections, length: text.length + delta) else { return nil }
        return Plan(range: range, replacement: result as String, selections: normalized, changes: changes, inverse: inverse)
    }
    static func rectangle(_ string: String, firstLine: Int, lastLine: Int, columns: Range<Int>, tabWidth: Int) -> [Selection] {
        let text = string as NSString, metrics = TextMetrics(string), width = min(16, max(1, tabWidth))
        guard firstLine >= 0, lastLine >= firstLine, lastLine < metrics.starts.count, columns.lowerBound >= 0 else { return [] }
        return (firstLine...lastLine).map { line in
            let start = metrics.starts[line], end = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
            var contentEnd = end
            while contentEnd > start && (text.character(at: contentEnd - 1) == 10 || text.character(at: contentEnd - 1) == 13) { contentEnd -= 1 }
            let body = text.substring(with: NSRange(location: start, length: contentEnd - start))
            var column = 0, offset = start
            var left: (Int, Int)?, right: (Int, Int)?
            for character in body {
                let nextColumn = column + (character == "\t" ? width - column % width : 1)
                let nextOffset = offset + String(character).utf16.count
                if left == nil && columns.lowerBound < nextColumn {
                    left = (offset, columns.lowerBound - column)
                }
                if right == nil && columns.upperBound <= nextColumn {
                    right = columns.upperBound == column ? (offset, 0) : (nextOffset, nextColumn - columns.upperBound)
                }
                offset = nextOffset; column = nextColumn
            }
            let lower = left ?? (contentEnd, max(0, columns.lowerBound - column))
            if columns.isEmpty {
                // A caret inside a tab replaces that tab while retaining its right-hand cells.
                if lower.0 < contentEnd && text.character(at: lower.0) == 9 && lower.1 > 0 {
                    let prefix = text.substring(with: NSRange(location: start, length: lower.0 - start))
                    var tabColumn = 0
                    for character in prefix { tabColumn += character == "\t" ? width - tabColumn % width : 1 }
                    return Selection(NSRange(location: lower.0, length: 1), prefix: lower.1, suffix: width - tabColumn % width - lower.1, columns: columns)
                }
                return Selection(NSRange(location: lower.0, length: 0), prefix: lower.1, columns: columns)
            }
            let upper = right ?? (contentEnd, 0)
            return Selection(NSRange(location: lower.0, length: max(0, upper.0 - lower.0)), prefix: lower.1, suffix: upper.1, columns: columns)
        }
    }
}

extension MultiSelection {
    static func indent(_ string: String, selections: [Selection], remove: Bool, settings: IndentationSettings) -> Plan? {
        let text = string as NSString, metrics = TextMetrics(string)
        guard normalize(selections, length: text.length) != nil else { return nil }
        var starts: Set<Int> = []
        for selection in selections {
            let first = metrics.lineNumber(at: selection.range.location) - 1
            let last = metrics.lineNumber(at: selection.range.length == 0 ? selection.range.location : NSMaxRange(selection.range) - 1) - 1
            for line in first...last { starts.insert(metrics.starts[line]) }
        }
        var pieces: [Piece] = [], shifts: [Int: Int] = [:]
        for start in starts.sorted() {
            if remove {
                var count = 0, columns = 0
                if start < text.length && text.character(at: start) == 9 { count = 1; columns = settings.width }
                else { while count < settings.width && start + count < text.length && text.character(at: start + count) == 32 { count += 1 }; columns = count }
                if count > 0 { pieces.append(Piece(range: NSRange(location: start, length: count), replacement: "", caret: 0, padding: 0)); shifts[start] = -columns }
            } else {
                let value = settings.useSpaces ? String(repeating: " ", count: settings.width) : "\t"
                pieces.append(Piece(range: NSRange(location: start, length: 0), replacement: value, caret: value.utf16.count, padding: 0)); shifts[start] = settings.width
            }
        }
        guard let plan = build(string, pieces: pieces) else { return nil }
        let changed = text.replacingCharacters(in: plan.range, with: plan.replacement) as NSString
        let newMetrics = TextMetrics(changed as String)
        func mapped(_ point: Int, includeInsertion: Bool) -> Int {
            var delta = 0
            for change in plan.changes {
                if point < change.range.location { break }
                if change.range.length == 0 {
                    if point > change.range.location || includeInsertion { delta += change.replacement.utf16.count }
                } else if point < NSMaxRange(change.range) { return change.range.location + delta }
                else { delta += change.replacement.utf16.count - change.range.length }
            }
            return point + delta
        }
        let result = selections.map { selection -> Selection in
            let line = metrics.lineNumber(at: selection.range.location) - 1
            if let columns = selection.columns {
                let shift = shifts[metrics.starts[line]] ?? 0
                let newColumns = max(0, columns.lowerBound + shift)..<max(0, columns.upperBound + shift)
                let start = newMetrics.starts[line], end = line + 1 < newMetrics.starts.count ? newMetrics.starts[line + 1] : changed.length
                let body = changed.substring(with: NSRange(location: start, length: end - start))
                var fresh = rectangle(body, firstLine: 0, lastLine: 0, columns: newColumns, tabWidth: settings.width)[0]
                fresh.range.location += start
                fresh.preferredColumn = selection.preferredColumn.map { max(0, $0 + shift) }
                return fresh
            }
            let start = mapped(selection.range.location, includeInsertion: selection.range.length == 0), end = mapped(NSMaxRange(selection.range), includeInsertion: false)
            var result = Selection(NSRange(location: start, length: selection.range.length == 0 ? 0 : max(0, end - start)), prefix: selection.prefix)
            result.anchor = selection.anchor.map { mapped($0, includeInsertion: selection.range.length == 0) }
            result.head = selection.head.map { mapped($0, includeInsertion: selection.range.length == 0) }
            result.preferredColumn = selection.preferredColumn.map { max(0, $0 + (shifts[metrics.starts[line]] ?? 0)) }
            return result
        }
        guard let normalized = normalize(result, length: changed.length) else { return nil }
        return Plan(range: plan.range, replacement: plan.replacement, selections: normalized, changes: plan.changes, inverse: plan.inverse)
    }
}

extension MultiSelection {
    static func deletingWords(_ string: String, selections: [Selection], backwards: Bool, wordBoundary: (Int, Bool) -> Int) -> Plan? {
        let text = string as NSString
        guard normalize(selections, length: text.length) != nil else { return nil }
        var pieces = selections.map { selection -> Piece in
            if selection.columns?.isEmpty == true && selection.range.length > 0 {
                let prefix = backwards ? 0 : selection.prefix, suffix = backwards ? selection.suffix : 0
                return Piece(range: selection.range, replacement: String(repeating: " ", count: prefix + suffix), caret: prefix, padding: 0)
            }
            if selection.range.length > 0 { return Piece(range: selection.range, replacement: String(repeating: " ", count: selection.prefix + selection.suffix), caret: selection.prefix, padding: 0) }
            if selection.prefix > 0 { return Piece(range: selection.range, replacement: "", caret: 0, padding: backwards ? 0 : selection.prefix) }
            var other = wordBoundary(selection.range.location, backwards)
            if other == NSNotFound { other = backwards ? 0 : text.length }
            other = min(text.length, max(0, other))
            return Piece(range: NSRange(location: min(other, selection.range.location), length: abs(other - selection.range.location)), replacement: "", caret: 0, padding: 0)
        }
        pieces.sort { $0.range.location < $1.range.location }
        var merged: [Piece] = []
        for piece in pieces {
            if let previous = merged.last, NSMaxRange(previous.range) > piece.range.location || (NSMaxRange(previous.range) == piece.range.location && previous.replacement.isEmpty && piece.replacement.isEmpty) {
                guard previous.replacement.isEmpty && piece.replacement.isEmpty else { return nil }
                merged[merged.count - 1] = Piece(range: NSRange(location: previous.range.location, length: max(NSMaxRange(previous.range), NSMaxRange(piece.range)) - previous.range.location), replacement: "", caret: 0, padding: 0)
            } else { merged.append(piece) }
        }
        return build(string, pieces: merged)
    }
}


extension MultiSelection {
    enum LineDeletionStyle { case windows, macOS }
    // Windows line commands act from the active caret and retain the line break.
    // AppKit commands delete a selection first and join the next line at an empty EOL caret.
    static func deletingToLineBoundary(_ string: String, selections: [Selection], backwards: Bool, style: LineDeletionStyle, tabWidth: Int, metrics supplied: TextMetrics? = nil) -> Plan? {
        let text = string as NSString
        guard normalize(selections, length: text.length) != nil else { return nil }
        let metrics = supplied?.length == text.length ? supplied! : TextMetrics(string)
        var pieces: [Piece] = []
        for selection in selections {
            let selected = selection.columns?.isEmpty == false || (selection.columns == nil && selection.range.length > 0)
            if style == .macOS && selected {
                pieces.append(Piece(range: selection.range, replacement: String(repeating: " ", count: selection.prefix + selection.suffix), caret: selection.prefix, padding: 0))
                continue
            }
            var caret = Selection(NSRange(location: selection.head ?? NSMaxRange(selection.range), length: 0), prefix: selection.prefix)
            if let columns = selection.columns {
                let line = metrics.lineNumber(at: selection.range.location) - 1
                let start = metrics.starts[line], end = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
                caret = rectangle(text.substring(with: NSRange(location: start, length: end - start)), firstLine: 0, lastLine: 0, columns: columns.upperBound..<columns.upperBound, tabWidth: tabWidth)[0]
                caret.range.location += start
            }
            let line = metrics.lineNumber(at: caret.range.location) - 1
            let start = metrics.starts[line], next = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
            var end = next
            while end > start && (text.character(at: end - 1) == 10 || text.character(at: end - 1) == 13) { end -= 1 }
            let position = min(end, max(start, caret.range.location))
            if backwards {
                // AppKit treats an externally supplied insertion point inside CRLF as
                // the start of its second code unit: backward line deletion is a no-op.
                if style == .macOS && caret.range.location > end {
                    pieces.append(Piece(range: NSRange(location: caret.range.location, length: 0), replacement: "", caret: 0, padding: 0))
                    continue
                }
                let limit = caret.range.length > 0 ? NSMaxRange(caret.range) : position
                pieces.append(Piece(range: NSRange(location: start, length: limit - start), replacement: String(repeating: " ", count: caret.suffix), caret: 0, padding: 0))
            } else {
                let limit = style == .macOS && position == end && caret.prefix == 0 ? next : end
                let value = String(repeating: " ", count: caret.prefix)
                pieces.append(Piece(range: NSRange(location: position, length: limit - position), replacement: value, caret: value.utf16.count, padding: 0))
            }
        }
        pieces.sort { $0.range.location == $1.range.location ? $0.range.length < $1.range.length : $0.range.location < $1.range.location }
        var merged: [Piece] = []
        for piece in pieces {
            guard let previous = merged.last, NSMaxRange(previous.range) >= piece.range.location else { merged.append(piece); continue }
            let lower = previous.range.location, upper = max(NSMaxRange(previous.range), NSMaxRange(piece.range))
            let value: String
            if previous.replacement.isEmpty && piece.replacement.isEmpty { value = "" }
            else if style == .windows {
                // Only the surviving outside tab/virtual fragment belongs to the union.
                if backwards {
                    value = NSMaxRange(previous.range) == NSMaxRange(piece.range) ? String(repeating: " ", count: min(previous.replacement.utf16.count, piece.replacement.utf16.count)) : (NSMaxRange(previous.range) > NSMaxRange(piece.range) ? previous.replacement : piece.replacement)
                } else {
                    value = lower == piece.range.location ? String(repeating: " ", count: min(previous.replacement.utf16.count, piece.replacement.utf16.count)) : previous.replacement
                }
            } else if NSMaxRange(previous.range) == piece.range.location {
                merged.append(piece); continue
            } else { return nil }
            merged[merged.count - 1] = Piece(range: NSRange(location: lower, length: upper - lower), replacement: value, caret: backwards ? 0 : value.utf16.count, padding: 0)
        }
        return build(string, pieces: merged)
    }
}

extension MultiSelection {
    static func changingCase(_ string: String, selections: [Selection], mode: CaseConversion.Mode, tabWidth: Int = 4, randomUppercase: () -> Bool = { Bool.random() }) -> Plan? {
        let text = string as NSString, width = min(16, max(1, tabWidth))
        guard let selections = normalize(selections, length: text.length) else { return nil }
        let metrics = TextMetrics(string)
        var pieces: [Piece] = [], result: [Selection] = [], delta = 0
        for selection in selections {
            let selected = selection.columns.map { !$0.isEmpty } ?? (selection.range.length > 0)
            let original = text.substring(with: selection.range)
            let value = selected ? CaseConversion.convert(original, mode: mode, randomUppercase: randomUppercase) : original
            pieces.append(Piece(range: selection.range, replacement: value, caret: value.utf16.count, padding: 0))
            var fresh = selection
            fresh.range = NSRange(location: selection.range.location + delta, length: value.utf16.count)
            if let head = selection.head, let anchor = selection.anchor {
                fresh.anchor = head < anchor ? NSMaxRange(fresh.range) : fresh.range.location
                fresh.head = head < anchor ? fresh.range.location : NSMaxRange(fresh.range)
            }
            fresh.preferredColumn = nil
            result.append(fresh)
            delta += value.utf16.count - selection.range.length
        }
        guard let plan = build(string, pieces: pieces) else { return nil }
        if plan.changes.isEmpty { return Plan(range: plan.range, replacement: plan.replacement, selections: selections, changes: [], inverse: []) }
        if selections.contains(where: { $0.columns != nil }) {
            let changed = text.replacingCharacters(in: plan.range, with: plan.replacement) as NSString
            let changedMetrics = TextMetrics(changed as String)
            func column(_ source: NSString, metrics: TextMetrics, at point: Int) -> Int {
                let start = metrics.starts[metrics.lineNumber(at: point) - 1]
                var column = 0
                for c in source.substring(with: NSRange(location: start, length: point - start)) { column += c == "\t" ? width - column % width : 1 }
                return column
            }
            for index in result.indices {
                guard let columns = selections[index].columns else { continue }
                let old = selections[index], fresh = result[index]
                let lowerColumn = column(changed, metrics: changedMetrics, at: fresh.range.location)
                let upperColumn = column(changed, metrics: changedMetrics, at: NSMaxRange(fresh.range))
                let virtualRight = max(0, columns.upperBound - column(text, metrics: metrics, at: NSMaxRange(old.range)))
                let lower = lowerColumn + old.prefix
                let upper = max(lower, upperColumn - old.suffix + virtualRight)
                result[index].columns = lower..<upper
            }
            result = retargetColumns(changed as String, selections: result, tabWidth: width, metrics: changedMetrics)
        }
        guard let normalized = normalize(result, length: text.length + delta) else { return nil }
        return Plan(range: plan.range, replacement: plan.replacement, selections: normalized, changes: plan.changes, inverse: plan.inverse)
    }
}
