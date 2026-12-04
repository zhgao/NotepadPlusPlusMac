import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let app = App(); app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 250), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        app.tabs.frame = app.window.contentView!.bounds; app.tabs.autoresizingMask = [.width, .height]; app.window.contentView = app.tabs
        app.newDocument(nil); app.window.makeKeyAndOrderFront(nil)
        let editor = app.editors[0], scroll = editor.enclosingScrollView!, ruler = scroll.verticalRulerView as! LineRuler
        editor.string = "one\r\ntwo\nthree\r"
        app.window.layoutIfNeeded()
        let layout = editor.layoutManager!, container = editor.textContainer!; layout.ensureLayout(for: container)
        let offset = editor.textContainerOrigin.y - scroll.contentView.bounds.origin.y
        func y(_ location: Int) -> CGFloat { layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: location), effectiveRange: nil).midY + offset }
        precondition(ruler.line(at: y(0)) == 0 && ruler.line(at: y(5)) == 1 && ruler.line(at: y(9)) == 2)
        precondition(ruler.line(at: layout.extraLineFragmentRect.midY + offset) == 3)
        precondition(ruler.line(at: -100) == nil && ruler.line(at: 10000) == nil)
        let click = ruler.convert(NSPoint(x: 5, y: y(5)), to: nil)
        let event = NSEvent.mouseEvent(with: .leftMouseDown, location: click, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        ruler.mouseDown(with: event); precondition(app.documents[0].bookmarks.lines == [1])
        ruler.mouseDown(with: event); precondition(app.documents[0].bookmarks.lines.isEmpty)
        editor.string = ""; layout.ensureLayout(for: container)
        precondition(ruler.line(at: layout.extraLineFragmentRect.midY + offset) == 0)
        editor.string = String(repeating: "a", count: 300) + "\nnext"
        app.wrapsLines = true; app.applyWrap(to: editor); layout.ensureLayout(for: container)
        let firstY = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: 0), effectiveRange: nil).midY
        let wrappedY = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: 200), effectiveRange: nil).midY
        precondition(wrappedY > firstY && ruler.line(at: wrappedY + offset) == 0)
        editor.string = (0..<100).map { "line \($0)" }.joined(separator: "\n")
        layout.ensureLayout(for: container); scroll.contentView.scroll(to: NSPoint(x: 0, y: 300)); scroll.reflectScrolledClipView(scroll.contentView)
        let target = (editor.string as NSString).range(of: "line 25").location
        let scrollOffset = editor.textContainerOrigin.y - scroll.contentView.bounds.origin.y
        let targetY = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: target), effectiveRange: nil).midY + scrollOffset
        precondition(scroll.contentView.bounds.origin.y > 0 && ruler.line(at: targetY) == 25)
        print("Bookmark ruler integration passed")
    }
}
