import AppKit

struct SavedViewport: Codable, Equatable {
    struct Fold: Codable, Equatable {
        let line: Int
        let last: Int
    }
    var x: Double
    var character: Int?
    var fraction: Double?
    var folds: [Fold]
}

extension SQLTextView {
    // Layout and ruler changes also move the clip origin. Only explicit
    // scrolling or navigation should supersede a pending reading position.
    @objc func userScrolled(_ notification: Notification) { zoomAnchor = nil; pendingViewport?.follow = false }

    @objc func viewportChanged(_ notification: Notification) {
        viewportSyntax?.schedule(self)
        scheduleZoomCorrection()
        onViewportChange?()
    }

    func captureViewport() -> SavedViewport? {
        guard let scroll = enclosingScrollView, let manager = layoutManager,
              let container = textContainer, let storage = textStorage else { return nil }
        let origin = scroll.contentView.bounds.origin
        if let pending = pendingViewport, pending.follow, pending.selection == selectedRange() { return pending.state }
        let marks = folding.collapsed.sorted().compactMap { line -> SavedViewport.Fold? in
            guard let block = folding.blocks[line] else { return nil }
            return .init(line: line, last: block.last)
        }
        var state = SavedViewport(x: origin.x, folds: marks)
        // The marked preview can have a different UTF-16 length from the saved text.
        guard composition == nil, storage.length > 0, origin.y > 0 else { return state }
        // Resolving a distant glyph can move the clip during the query.
        // Never combine the old origin with the newly laid-out fragment.
        for _ in 0..<3 {
            let top = scroll.contentView.bounds.minY
            let y = top - textContainerOrigin.y
            guard y >= 0 else { return state }
            let glyph = manager.glyphIndex(for: NSPoint(x: 0, y: y), in: container)
            guard glyph < manager.numberOfGlyphs else { return state }
            var run = NSRange()
            let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &run)
            guard rect.height > 0, run.length > 0 else { return state }
            let character = manager.characterIndexForGlyph(at: run.location)
            if top != scroll.contentView.bounds.minY { continue }
            state.character = character
            state.fraction = min(1, max(0, (y - rect.minY) / rect.height))
            break
        }
        return state
    }

    // Ruler tiling can move a clip again after the zoom scroll. Wait for
    // the clip notification or tab activation, not a fixed layout delay.
    func scheduleZoomCorrection() {
        guard zoomAnchor != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil, let pending = self.zoomAnchor else { return }
            guard let anchor = pending.state.character, let fraction = pending.state.fraction,
                  self.multiRevision?() == pending.revision, self.selectedRange() == pending.selection,
                  self.composition == nil, let visible = self.captureViewport(),
                  visible.character == anchor, let actual = visible.fraction,
                  let manager = self.layoutManager, anchor < (self.textStorage?.length ?? 0) else { self.zoomAnchor = nil; return }
            let glyph = manager.glyphIndexForCharacter(at: anchor)
            let height = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).height
            guard abs(actual - fraction) * height >= 1 else { return }
            self.zoomAnchor = nil
            var corrected = visible
            corrected.fraction = fraction
            self.scrollToSnapshot(corrected, legacyY: nil)
        }
    }

    func restoreViewport(_ state: SavedViewport?, legacyY: Double?, language: SyntaxLanguage) {
        pendingViewport = nil
        scrollToSnapshot(state, legacyY: legacyY)
        guard let state else { return }
        let waitForFolds = !state.folds.isEmpty && language != .plain
        let waitForWidth = state.character != nil && textContainer?.widthTracksTextView == true
        if waitForFolds || waitForWidth {
            pendingViewport = (state, legacyY, language, selectedRange(), true)
        }
    }

    func restoreAfterRulerUpdate() {
        guard let pending = pendingViewport, pending.state.folds.isEmpty || pending.language == .plain else { return }
        pendingViewport = nil
        if pending.follow && pending.selection == selectedRange() {
            enclosingScrollView?.layoutSubtreeIfNeeded()
            scrollToSnapshot(pending.state, legacyY: pending.legacyY)
        }
    }

    func restoreParsedFolds(language: SyntaxLanguage) {
        guard let pending = pendingViewport, !pending.state.folds.isEmpty else { return }
        pendingViewport = nil
        guard pending.language == language, !hasMarkedText() else { return }
        let selections = editingSelections
        let headers = Set(pending.state.folds.compactMap { mark -> Int? in
            guard let block = folding.blocks[mark.line], block.last == mark.last else { return nil }
            // Navigation while the parser ran takes precedence over a saved fold.
            guard !selections.contains(where: {
                block.hidden.contains($0.range.location) || NSIntersectionRange($0.range, NSRange(block.hidden)).length > 0
            }) else { return nil }
            return mark.line
        })
        guard !headers.isEmpty else { return }
        let unchanged = pending.follow && pending.selection == selectedRange()
        let target = unchanged ? pending.state : captureViewport()
        setFolds(headers)
        if let target { scrollToSnapshot(target, legacyY: unchanged ? pending.legacyY : nil) }
    }

    func scrollToSnapshot(_ state: SavedViewport?, legacyY: Double?) {
        guard let manager = layoutManager, let container = textContainer, let storage = textStorage,
              let scroll = enclosingScrollView else { return }
        let left = -(scroll.verticalRulerView?.ruleThickness ?? 0)
        let savedX = state?.x ?? left
        let x = !container.widthTracksTextView && savedX.isFinite ? max(left, savedX) : left
        var y = legacyY.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0
        guard x > left || y > 0 || state?.character != nil else { return }
        if let offset = state?.character, offset >= 0, offset < storage.length,
           let fraction = state?.fraction, fraction.isFinite, (0...1).contains(fraction) {
            // Include a viewport below the target. Laying out just the anchor
            // lets AppKit clamp the scroll origin up by an entire page.
            manager.ensureLayout(forCharacterRange: NSRange(location: offset, length: 1))
            let glyph = manager.glyphIndexForCharacter(at: offset)
            var rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let viewport = scroll.contentView.bounds.size
            manager.ensureLayout(forBoundingRect: NSRect(x: 0, y: rect.minY,
                width: max(1, viewport.width), height: viewport.height + rect.height * 2), in: container)
            rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            if rect.height > 0 { y = textContainerOrigin.y + rect.minY + fraction * rect.height }
        } else {
            manager.ensureLayout(for: container)
        }
        let point = NSPoint(x: min(x, bounds.width), y: min(y, bounds.height))
        scroll.contentView.scroll(to: point)
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
