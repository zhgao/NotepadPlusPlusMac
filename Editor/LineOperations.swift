import Foundation

enum LineOperations {
    struct Edit { let range: NSRange; let replacement: String; let selection: NSRange }

    static func trimTrailingWhitespace(_ string: String, selection: NSRange) -> Edit? {
        let text = string as NSString
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location <= text.length, selection.length <= text.length - selection.location else { return nil }
        var removals: [NSRange] = []
        var position = 0
        while position < text.length {
            var end = 0, contentsEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
            var trimmedEnd = contentsEnd
            while trimmedEnd > position {
                let unit = text.character(at: trimmedEnd - 1)
                if unit != 32 && unit != 9 { break }
                trimmedEnd -= 1
            }
            if trimmedEnd < contentsEnd { removals.append(NSRange(location: trimmedEnd, length: contentsEnd - trimmedEnd)) }
            position = end
        }
        guard !removals.isEmpty else { return nil }
        let result = NSMutableString(string: string)
        for range in removals.reversed() { result.deleteCharacters(in: range) }
        func mapped(_ point: Int) -> Int {
            let removed = removals.reduce(0) { $0 + min($1.length, max(0, point - $1.location)) }
            return point - removed
        }
        let start = mapped(selection.location), end = mapped(NSMaxRange(selection))
        return Edit(range: NSRange(location: 0, length: text.length), replacement: result as String, selection: NSRange(location: start, length: end - start))
    }
    static func changeCase(_ string: String, selection: NSRange, uppercase: Bool) -> Edit? {
        let text = string as NSString
        guard selection.location != NSNotFound, selection.location >= 0, selection.length > 0,
              selection.location <= text.length, selection.length <= text.length - selection.location else { return nil }
        let original = text.substring(with: selection)
        let replacement = uppercase ? original.uppercased() : original.lowercased()
        guard original != replacement else { return nil }
        return Edit(range: selection, replacement: replacement, selection: NSRange(location: selection.location, length: (replacement as NSString).length))
    }
    private static func lineRange(_ text: NSString, selection: NSRange) -> NSRange? {
        guard selection.location != NSNotFound, selection.location <= text.length, selection.length <= text.length - selection.location else { return nil }
        let first = text.lineRange(for: NSRange(location: selection.location, length: 0))
        if selection.length == 0 { return first }
        let last = text.lineRange(for: NSRange(location: NSMaxRange(selection) - 1, length: 0))
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }
    private static func previousSeparator(_ text: NSString, before position: Int) -> String {
        guard position > 0 else { return "\n" }
        if text.character(at: position - 1) == 10 { return position > 1 && text.character(at: position - 2) == 13 ? "\r\n" : "\n" }
        if text.character(at: position - 1) == 13 { return "\r" }
        let prefix = text.substring(to: position) as NSString
        let lastLF = prefix.range(of: "\n", options: .backwards).location
        let lastCR = prefix.range(of: "\r", options: .backwards).location
        if lastLF != NSNotFound && (lastCR == NSNotFound || lastLF > lastCR) { return lastLF > 0 && prefix.character(at: lastLF - 1) == 13 ? "\r\n" : "\n" }
        return lastCR != NSNotFound ? "\r" : "\n"
    }
    static func duplicate(_ string: String, selection: NSRange) -> Edit? {
        let text = string as NSString
        guard let range = lineRange(text, selection: selection), text.length > 0 else { return nil }
        let block = text.substring(with: range), end = NSMaxRange(range)
        let hasTerminator = range.length > 0 && (text.character(at: end - 1) == 10 || text.character(at: end - 1) == 13)
        let insertion = hasTerminator ? block : previousSeparator(text, before: range.location) + block
        let offset = (insertion as NSString).length - range.length
        return Edit(range: NSRange(location: end, length: 0), replacement: insertion, selection: NSRange(location: selection.location + range.length + offset, length: selection.length))
    }
    static func delete(_ string: String, selection: NSRange) -> Edit? {
        let text = string as NSString
        guard var range = lineRange(text, selection: selection), text.length > 0 else { return nil }
        let terminated = range.length > 0 && (text.character(at: NSMaxRange(range) - 1) == 10 || text.character(at: NSMaxRange(range) - 1) == 13)
        if NSMaxRange(range) == text.length && range.location > 0 && !terminated {
            let last = text.character(at: range.location - 1)
            if last == 10 { let size = range.location > 1 && text.character(at: range.location - 2) == 13 ? 2 : 1; range.location -= size; range.length += size }
            else if last == 13 { range.location -= 1; range.length += 1 }
        }
        guard range.length > 0 else { return nil }
        return Edit(range: range, replacement: "", selection: NSRange(location: range.location, length: 0))
    }
    static func indent(_ string: String, selection: NSRange, remove: Bool, spacesPerTab: Int = 4, useSpaces: Bool = false) -> Edit? {
        let text = string as NSString
        guard let range = lineRange(text, selection: selection), spacesPerTab > 0 else { return nil }
        var changes: [(position: Int, removed: Int, inserted: String)] = []
        var position = range.location
        repeat {
            if remove {
                var count = 0
                if position < text.length && text.character(at: position) == 9 { count = 1 }
                else { while count < spacesPerTab && position + count < text.length && text.character(at: position + count) == 32 { count += 1 } }
                if count > 0 { changes.append((position, count, "")) }
            } else { changes.append((position, 0, useSpaces ? String(repeating: " ", count: spacesPerTab) : "\t")) }
            guard position < NSMaxRange(range) else { break }
            let next = NSMaxRange(text.lineRange(for: NSRange(location: position, length: 0)))
            guard next > position else { break }; position = next
        } while position < NSMaxRange(range)
        guard !changes.isEmpty else { return nil }
        let mutable = NSMutableString(string: text.substring(with: range))
        for change in changes.reversed() { mutable.replaceCharacters(in: NSRange(location: change.position - range.location, length: change.removed), with: change.inserted) }
        func mapped(_ point: Int, includeAtPoint: Bool) -> Int {
            var delta = 0
            for change in changes {
                if point < change.position { break }
                if change.removed == 0 { if point > change.position || includeAtPoint { delta += (change.inserted as NSString).length } }
                else if point < change.position + change.removed { return change.position + delta }
                else { delta -= change.removed }
            }
            return point + delta
        }
        let start = mapped(selection.location, includeAtPoint: selection.length == 0)
        let end = selection.length == 0 ? start : mapped(NSMaxRange(selection), includeAtPoint: false)
        return Edit(range: range, replacement: mutable as String, selection: NSRange(location: start, length: max(0, end - start)))
    }
    private static func endingLength(_ text: NSString, _ range: NSRange) -> Int {
        let end = NSMaxRange(range)
        guard range.length > 0 else { return 0 }
        if text.character(at: end - 1) == 10 { return range.length > 1 && text.character(at: end - 2) == 13 ? 2 : 1 }
        return text.character(at: end - 1) == 13 ? 1 : 0
    }
    static func join(_ string: String, selection: NSRange) -> Edit? {
        let text = string as NSString
        guard selection.length > 0, let range = lineRange(text, selection: selection) else { return nil }
        let end = NSMaxRange(range) - endingLength(text, range)
        guard end > range.location else { return nil }
        let body = text.substring(with: NSRange(location: range.location, length: end - range.location))
        let replacement = body.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        guard body != replacement else { return nil }
        return Edit(range: NSRange(location: range.location, length: end - range.location), replacement: replacement, selection: NSRange(location: range.location, length: (replacement as NSString).length))
    }
    static func move(_ string: String, selection: NSRange, up: Bool) -> Edit? {
        let text = string as NSString
        guard let block = lineRange(text, selection: selection), text.length > 0 else { return nil }
        let blockEnd = NSMaxRange(block), blockEnding = endingLength(text, block)
        if up {
            guard block.location > 0 else { return nil }
            let previous = text.lineRange(for: NSRange(location: block.location - 1, length: 0))
            guard NSMaxRange(previous) == block.location else { return nil }
            let previousEnding = endingLength(text, previous)
            guard previousEnding > 0 else { return nil }
            let before = text.substring(with: previous), moving = text.substring(with: block)
            let replacement: String
            if blockEnding > 0 { replacement = moving + before }
            else {
                let content = text.substring(with: NSRange(location: previous.location, length: previous.length - previousEnding))
                let separator = text.substring(with: NSRange(location: block.location - previousEnding, length: previousEnding))
                replacement = moving + separator + content
            }
            let newStart = previous.location + min(selection.location - block.location, block.length)
            return Edit(range: NSRange(location: previous.location, length: previous.length + block.length), replacement: replacement, selection: NSRange(location: newStart, length: min(selection.length, block.length - (newStart - previous.location))))
        }
        guard blockEnding > 0 else { return nil }
        let next: NSRange
        if blockEnd < text.length { next = text.lineRange(for: NSRange(location: blockEnd, length: 0)) }
        else { next = NSRange(location: blockEnd, length: 0) }
        let nextEnding = endingLength(text, next)
        let moving = text.substring(with: block), following = text.substring(with: next)
        let replacement: String, shift: Int, selectedLimit: Int
        if nextEnding > 0 { replacement = following + moving; shift = next.length; selectedLimit = block.length }
        else {
            let separator = text.substring(with: NSRange(location: blockEnd - blockEnding, length: blockEnding))
            let content = text.substring(with: NSRange(location: block.location, length: block.length - blockEnding))
            replacement = following + separator + content; shift = next.length + blockEnding; selectedLimit = block.length - blockEnding
        }
        let relative = min(selection.location - block.location, selectedLimit)
        return Edit(range: NSRange(location: block.location, length: block.length + next.length), replacement: replacement, selection: NSRange(location: block.location + shift + relative, length: min(selection.length, selectedLimit - relative)))
    }
}
