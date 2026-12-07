import AppKit

extension App {
    @objc func convertSelectedCase(_ sender: NSMenuItem) {
        guard let mode = CaseConversion.Mode(rawValue: sender.tag) else { return }
        applyCaseConversion(mode)
    }
    func applyCaseConversion(_ mode: CaseConversion.Mode) {
        caseConversionGeneration += 1
        caseConversionWorker.invalidate()
        let wasPending = pendingCaseConversion != nil
        pendingCaseConversion = nil
        if wasPending { updateStatus() }
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView, editor.isEditable, editor.hasMultipleSelectedText else { return }
        let text = editor.string, selections = editor.editingSelections, settings = resolvedIndentation(for: editor)
        let document = documents[current], revision = document.metricsGeneration, generation = caseConversionGeneration
        let perform = { MultiSelection.changingCase(text, selections: selections, mode: mode, tabWidth: settings.width) }
        let apply: (MultiSelection.Plan?) -> Void = { [weak self, weak editor, weak document] plan in
            guard let self, self.caseConversionGeneration == generation else { return }
            self.pendingCaseConversion = nil
            guard let editor, let document, self.editors.indices.contains(self.current), self.editors[self.current] === editor,
                  self.documents[self.current] === document, document.metricsGeneration == revision, editor.isEditable,
                  editor.string.utf16.elementsEqual(text.utf16), editor.editingSelections == selections,
                  self.resolvedIndentation(for: editor) == settings else { self.updateStatus(); return }
            if let plan { editor.applyMultiple(plan, beforeSelections: selections) }
            self.updateStatus()
        }
        // Keep small conversions immediate; scan and build large selections off the UI thread.
        if selections.reduce(0, { $0 + $1.range.length }) <= 64_000 && text.utf16.count <= 256_000 { apply(perform()) }
        else {
            pendingCaseConversion = generation
            status.stringValue = "正在转换大小写…"
            caseConversionWorker.submit(after: 0) {
                let plan = perform()
                DispatchQueue.main.async { apply(plan) }
            }
        }
    }
}
