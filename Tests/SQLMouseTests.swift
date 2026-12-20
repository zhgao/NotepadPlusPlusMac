import AppKit

@main struct SQLMouseTests {
    static func main() {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let app = App(viewPreferences: UserDefaults(suiteName: suite)!)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 330),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.tabs.delegate = app
        app.newDocument(nil)
        let editor = app.editors[0] as! SQLTextView
        let nested = """
        WITH changed AS (
          WITH src AS (SELECT '🙂')
          INSERT INTO items (id, label) VALUES (1, '中文甲'), (2, '中文乙') RETURNING *
        )
        INSERT INTO audit (id, label) VALUES (3, '中文丙')
        """
        let mixed = """
        IF @ok = 1 INSERT t (id, label) VALUES (1, '中文甲'), (2, '中文乙') ELSE INSERT TOP (1) #u (id, label)
        VALUES (3, '中文丙')
        """
        let oracle = """
        INSERT FIRST
          WHEN n > 0 THEN INTO t (id, label) VALUES (1, CONCAT('中文甲','中文乙'))
          ELSE INTO u (id, label) VALUES (2, '中文丙')
        SELECT n FROM src
        """
        let mysql = """
        INSERT IGNORE t PARTITION (p1) (id, label)
        VALUES ROW(1, '中文甲'), ROW(2, '中文乙');
        INSERT INTO u (id, label) VALUES ROW(3, '中文丙');
        """
        func exercise(_ sql: String, sharedExpression: Bool = false) {
            let text = sql as NSString
            editor.string = sql
            app.documents[0].language = .sql
            app.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
            app.window.makeKeyAndOrderFront(nil)
            app.window.makeFirstResponder(editor)
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            app.window.displayIfNeeded()
            func click(_ index: Int, count: Int) {
                let layout = editor.layoutManager!, container = editor.textContainer!
                layout.ensureLayout(for: container)
                let glyph = layout.glyphIndexForCharacter(at: index)
                let rect = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
                let local = NSPoint(x: editor.textContainerOrigin.x + rect.minX + rect.width * 0.25,
                                    y: editor.textContainerOrigin.y + rect.midY)
                precondition(editor.characterIndexForInsertion(at: local) == index)
                let point = editor.convert(local, to: nil)
                func event(_ type: NSEvent.EventType) -> NSEvent {
                    NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: app.window.windowNumber, context: nil,
                                      eventNumber: 1, clickCount: count, pressure: 1)!
                }
                app.window.postEvent(event(.leftMouseUp), atStart: true)
                editor.mouseDown(with: event(.leftMouseDown))
            }
            let inner = text.range(of: "label").location
            let outer = text.range(of: "label", options: .backwards).location
            let a = text.range(of: "甲").location, b = text.range(of: "乙").location
            let c = text.range(of: "丙").location
            func expect(_ indices: [Int]) {
                let deadline = Date().addingTimeInterval(3)
                repeat {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                    let marked = [inner, outer, a, b, c].filter {
                        editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: $0, effectiveRange: nil) != nil
                    }
                    if marked == indices { return }
                } while Date() < deadline
                let actual = [inner, outer, a, b, c].filter {
                    editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: $0, effectiveRange: nil) != nil
                }
                fatalError("Got \(actual). Missing highlights at \(indices), selection \(editor.selectedRange())")
            }
            click(inner + 2, count: 1)
            expect([inner, a, b])
            click(c, count: 2)
            expect([outer, c])
            click(b, count: 2)
            expect(sharedExpression ? [inner, a, b] : [inner, b])
            precondition(editor.string == sql)
        }
        exercise(nested)
        exercise(mixed)
        exercise(oracle, sharedExpression: true)
        exercise(mysql)
    }
}
