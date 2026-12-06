import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let suite = "notemac.view-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let delegate = App(viewPreferences: defaults); delegate.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        delegate.newDocument(nil); let editor = delegate.editors[0]
        editor.string = "中文 SELECT 1"; delegate.documents[0].dirty = false; editor.setSelectedRange(NSRange(location: 3, length: 0))
        delegate.zoomIn(nil)
        precondition(editor.font?.pointSize == 14 && editor.string == "中文 SELECT 1" && !delegate.documents[0].dirty && editor.selectedRange().location == 3)
        delegate.newDocument(nil); precondition(delegate.editors[1].font?.pointSize == 14)
        delegate.toggleWrap(nil)
        delegate.toggleWhitespace(nil)
        precondition(delegate.editors.allSatisfy { $0.layoutManager?.showsInvisibleCharacters == true })
        let reopened = App(viewPreferences: defaults)
        reopened.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        reopened.newDocument(nil)
        precondition(reopened.editorFontSize == 14 && reopened.wrapsLines && reopened.showsWhitespace)
        precondition(reopened.editors[0].layoutManager?.showsInvisibleCharacters == true)
        precondition(reopened.editors[0].font?.pointSize == 14 && reopened.editors[0].textContainer?.widthTracksTextView == true)
        precondition(!delegate.documents[0].dirty && editor.string == "中文 SELECT 1" && editor.selectedRange().location == 3)
        delegate.documents[0].metrics = TextMetrics(String(repeating: "a\n", count: 100_000))
        delegate.setEditorFontSize(500); precondition(delegate.editorFontSize == 40 && delegate.editors[0].font?.pointSize == 40)
        precondition((delegate.editors[0].enclosingScrollView?.verticalRulerView?.ruleThickness ?? 0) > 48)
        delegate.setEditorFontSize(1); precondition(delegate.editorFontSize == 8)
        delegate.resetZoom(nil); precondition(delegate.editors.allSatisfy { $0.font?.pointSize == 13 })
        print("Editor zoom tests passed")
    }
}
