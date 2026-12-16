import Foundation

// Keep the legacy primary selection usable even if an optional snapshot is
// damaged. Decode raw integers before constructing ranges or allocating padding.
struct SavedSelections: Codable, Equatable {
    private struct Entry: Codable, Equatable {
        let location, length, prefix, suffix: Int
        let left, right, anchor, head, preferredColumn: Int?

        init(_ selection: MultiSelection.Selection) {
            location = selection.range.location
            length = selection.range.length
            prefix = selection.prefix
            suffix = selection.suffix
            left = selection.columns?.lowerBound
            right = selection.columns?.upperBound
            anchor = selection.anchor
            head = selection.head
            preferredColumn = selection.preferredColumn
        }
    }
    private let entries: [Entry]

    init?(_ selections: [MultiSelection.Selection]?) {
        guard let selections, (1...1000).contains(selections.count) else { return nil }
        entries = selections.map(Entry.init)
    }

    init(from decoder: Decoder) throws {
        guard var array = try? decoder.unkeyedContainer(), (1...1000).contains(array.count ?? 0) else {
            entries = []
            return
        }
        var decoded = [Entry]()
        while !array.isAtEnd {
            guard let entry = try? array.decode(Entry.self) else { entries = []; return }
            decoded.append(entry)
        }
        entries = decoded
    }

    func encode(to encoder: Encoder) throws {
        var array = encoder.unkeyedContainer()
        for entry in entries { try array.encode(entry) }
    }

    func restore(in text: NSString, primary: NSRange) -> [MultiSelection.Selection]? {
        func boundary(_ offset: Int) -> Bool {
            if offset == 0 || offset == text.length { return true }
            if text.character(at: offset - 1) == 13 && text.character(at: offset) == 10 { return false }
            return text.rangeOfComposedCharacterSequence(at: offset).location == offset
        }
        var selections = [MultiSelection.Selection]()
        var paddingBudget = 32_000_000
        for entry in entries {
            let start = entry.location
            guard start >= 0, start <= text.length, entry.length >= 0, entry.length <= text.length - start,
                  boundary(start), boundary(start + entry.length),
                  (0...paddingBudget).contains(entry.prefix), (0...16).contains(entry.suffix),
                  (0...(text.length * 16 + 32_000_000)).contains(entry.preferredColumn ?? 0) else { return nil }
            paddingBudget -= entry.prefix
            var selection = MultiSelection.Selection(NSRange(location: start, length: entry.length),
                                                      prefix: entry.prefix, suffix: entry.suffix)
            if entry.left != nil || entry.right != nil {
                guard let left = entry.left, let right = entry.right,
                      left >= 0, right >= left, right <= Int.max / 2,
                      right - left <= paddingBudget, left <= text.length * 16 + entry.prefix else { return nil }
                paddingBudget -= right - left
                selection.columns = left..<right
            }
            if entry.anchor != nil || entry.head != nil {
                guard let anchor = entry.anchor, let head = entry.head,
                      min(anchor, head) == start, max(anchor, head) == start + entry.length else { return nil }
                selection.anchor = anchor
                selection.head = head
            }
            selection.preferredColumn = entry.preferredColumn
            selections.append(selection)
        }
        guard let first = selections.first, first.range.location == primary.location,
              (first.columns == nil ? first.range.length : 0) == primary.length,
              MultiSelection.normalize(selections, length: text.length) == selections else { return nil }
        return selections
    }
}
