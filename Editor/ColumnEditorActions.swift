import AppKit

extension App {
    @objc func showColumnEditor(_ sender: Any?) {
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView, editor.isEditable else { return }
        guard window.attachedSheet == nil else { return }
        let text = editor.string, selections = editor.editingSelections, document = documents[current]
        let revision = document.metricsGeneration, settings = resolvedIndentation(for: editor)
        let panel = ColumnEditorPanel(source: text, selections: selections, tabWidth: settings.width) { [weak self, weak editor, weak document] prepared in
            guard let self, let editor, let document, self.editors.indices.contains(self.current), self.editors[self.current] === editor,
                  self.documents[self.current] === document, editor.isEditable, document.metricsGeneration == revision,
                  editor.string.utf16.elementsEqual(text.utf16), editor.editingSelections == selections, self.resolvedIndentation(for: editor) == settings else {
                return "文档、选区或缩进设置已改变，请取消并重新打开列编辑器"
            }
            editor.applyMultiple(prepared.plan, beforeSelections: selections)
            self.updateStatus()
            return nil
        }
        let defaults = columnEditorPreferences
        panel.restore(ColumnEditorPanel.State.load(from: defaults))
        panel.onClose = { [weak self, weak panel] in
            guard let panel else { return }
            panel.state.save(to: defaults)
            if self?.columnEditorPanel === panel { self?.columnEditorPanel = nil }
        }
        columnEditorPanel = panel; panel.show(attachedTo: window)
    }
}
