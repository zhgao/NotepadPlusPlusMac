import AppKit

extension SyntaxHighlighter.Kind {
    var color: NSColor {
        switch self {
        case .keyword: return .systemBlue
        case .string: return .systemRed
        case .number: return .systemPurple
        case .comment: return .systemGreen
        }
    }
}

// The full lexer retains context across viewport boundaries. Keep just the
// offsets and kind after parsing, not a temporary AppKit attribute per token.
final class ViewportSyntax {
    private struct Run {
        let start: Int32
        let end: Int32
        let kind: SyntaxHighlighter.Kind
    }
    private let runs: [Run]
    private var painted = IndexSet()
    func visibleColor(at index: Int) -> NSColor? {
        guard painted.contains(index) else { return nil }
        var low = 0, high = runs.count
        while low < high {
            let mid = (low + high) / 2
            if runs[mid].end <= index { low = mid + 1 } else { high = mid }
        }
        guard low < runs.count, runs[low].start <= index else { return nil }
        return runs[low].kind.color
    }

    func invalidate(_ view: SQLTextView) {
        if let layout = view.layoutManager {
            for range in painted.rangeView {
                layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(range))
            }
        }
        painted = IndexSet()
        view.needsDisplay = true
    }
    private var scheduled = false

    init(_ tokens: [SyntaxHighlighter.Token]) {
        runs = tokens.map { Run(start: Int32($0.range.location), end: Int32(NSMaxRange($0.range)), kind: $0.kind) }
    }

    func schedule(_ view: SQLTextView) {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self, let view, view.viewportSyntax === self else { return }
            self.scheduled = false
            self.paint(view)
        }
    }

    private func paint(_ view: SQLTextView) {
        guard let layout = view.layoutManager, let container = view.textContainer,
              let storage = view.textStorage, !view.visibleRect.isEmpty, view.window != nil else { return }
        let origin = view.textContainerOrigin
        let rect = view.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -80, dy: -100)
        // Scrolling a very large file can leave distant glyphs unlaid out.
        // Do not make a paint pass synchronously lay out the whole path to
        // them; the text view will schedule another pass after viewport layout.
        let glyphs = layout.glyphRange(forBoundingRectWithoutAdditionalLayout: rect, in: container)
        guard glyphs.length > 0, view.viewportSyntax === self else { return }
        let chars = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var visible = IndexSet(integersIn: chars.location..<NSMaxRange(chars))
        visible.subtract(view.folding.hidden)
        // A single unwrapped line can span the entire document. Clip each
        // such fragment horizontally instead of styling every offscreen word.
        if visible.count > 16384 {
            var clipped = IndexSet()
            layout.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, range, _ in
                guard used.intersects(rect) else { return }
                var draw = range
                if range.length > 4096 {
                    let first = layout.glyphIndex(for: NSPoint(x: max(0, rect.minX), y: used.midY), in: container)
                    let last = layout.glyphIndex(for: NSPoint(x: rect.maxX, y: used.midY), in: container)
                    draw = NSIntersectionRange(range, NSRange(location: min(first, last), length: abs(last - first) + 1))
                }
                if draw.length > 0 {
                    let part = layout.characterRange(forGlyphRange: draw, actualGlyphRange: nil)
                    clipped.insert(integersIn: part.location..<NSMaxRange(part))
                }
            }
            visible.formIntersection(clipped)
        }
        guard view.viewportSyntax === self, visible != painted else { return }
        let old = painted
        painted = visible
        for range in old.subtracting(visible).rangeView {
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(range))
        }
        for range in visible.subtracting(old).rangeView {
            var low = 0, high = runs.count
            while low < high {
                let mid = (low + high) / 2
                if runs[mid].end <= range.lowerBound { low = mid + 1 } else { high = mid }
            }
            for run in runs[low...] {
                if run.start >= range.upperBound { break }
                let start = max(Int(run.start), range.lowerBound)
                let end = min(Int(run.end), range.upperBound, storage.length)
                if start < end {
                    layout.addTemporaryAttribute(.foregroundColor, value: run.kind.color,
                                                 forCharacterRange: NSRange(location: start, length: end - start))
                }
            }
        }
        view.hasSyntaxColors = !painted.isEmpty
    }
}
