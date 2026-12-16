import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let suite = "notemac.whitespace-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let delegate = App(viewPreferences: defaults); delegate.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        delegate.newDocument(nil)
        let editor = delegate.editors[0], document = delegate.documents[0]
        let sql = "INSERT INTO t (id, name) VALUES (1, 'Alice');"
        editor.string = sql; document.language = .sql
        let ns = sql as NSString, column = ns.range(of: "name"), value = ns.range(of: "'Alice'")
        editor.setSelectedRange(NSRange(location: column.location, length: 0))
        delegate.scheduleSyntax(editor: editor, document: document)
        delegate.highlightSQL(editor, allowValue: false)
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
            if editor.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil && editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: value.location, effectiveRange: nil) != nil { break }
        }
        precondition(editor.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil)
        precondition(editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: column.location, effectiveRange: nil) != nil)
        precondition(editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: value.location, effectiveRange: nil) != nil)
        let oldSelection = editor.selectedRange(), oldDirty = document.dirty
        delegate.toggleWhitespace(nil)
        precondition(editor.layoutManager?.showsInvisibleCharacters == true)
        precondition(editor.string == sql && editor.selectedRange() == oldSelection && document.dirty == oldDirty)
        precondition(editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: value.location, effectiveRange: nil) != nil)
        delegate.toggleWhitespace(nil)
        precondition(editor.layoutManager?.showsInvisibleCharacters == false)
        let oldDelegate = application.delegate
        application.delegate = delegate
        defer { application.delegate = oldDelegate }
        let oldAppearance = application.appearance
        defer { application.appearance = oldAppearance }
        let appearanceItem = NSMenuItem()
        appearanceItem.tag = 2
        precondition(application.sendAction(#selector(App.chooseEditorAppearance(_:)), to: nil, from: appearanceItem))
        precondition(application.appearance?.name == .darkAqua)
        precondition(App(viewPreferences: defaults).appearanceSetting == .dark)
        precondition(editor.string == sql && editor.selectedRange() == oldSelection && document.dirty == oldDirty)
        precondition(editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: value.location, effectiveRange: nil) != nil)
        appearanceItem.tag = 1
        precondition(application.sendAction(#selector(App.chooseEditorAppearance(_:)), to: nil, from: appearanceItem))
        precondition(application.appearance?.name == .aqua)
        appearanceItem.tag = 0
        precondition(application.sendAction(#selector(App.chooseEditorAppearance(_:)), to: nil, from: appearanceItem))
        precondition(application.appearance == nil)
        // Switching to plain text invalidates queued syntax and leaves SQL backgrounds intact.
        document.language = .plain; delegate.scheduleSyntax(editor: editor, document: document)
        precondition(editor.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil)
        precondition(editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: value.location, effectiveRange: nil) != nil)
        let multi = "INSERT INTO t (id, name) VALUES (1, '张三'), (2, /*note*/ '李四');" as NSString
        editor.string = multi as String
        document.language = .sql
        editor.setSelectedRange(multi.range(of: "李四"))
        delegate.highlightAtCaret(nil)
        func highlighted(_ token: String) -> Bool {
            editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: multi.range(of: token).location, effectiveRange: nil) != nil
        }
        let reverseDeadline = Date().addingTimeInterval(3)
        while Date() < reverseDeadline && !highlighted("李四") {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        precondition(highlighted("name") && highlighted("李四"))
        precondition(!highlighted("note") && !highlighted("张三") && !highlighted("id"))
        let output = "INSERT INTO archive (oldLabel) VALUES (N'旧')\r\nGO 2 -- split\r\nWITH src AS (SELECT 2 AS n)\r\nINSERT TOP (COALESCE(@limit, 2)) PERCENT #t (id, label) OUTPUT INSERTED.label INTO @log (auditName) VALUES (1, N'甲'), (2, N'乙');" as NSString
        editor.string = output as String
        func painted(_ token: String) -> Bool {
            editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: output.range(of: token).location, effectiveRange: nil) != nil
        }
        func select(_ token: String, reverse: Bool = false) {
            editor.setSelectedRange(output.range(of: token))
            delegate.highlightSQL(editor, allowValue: reverse)
        }
        func waitForColor(_ token: String) {
            let limit = Date().addingTimeInterval(3)
            while !painted(token) && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            precondition(painted(token))
        }
        select("oldLabel")
        waitForColor("旧")
        precondition(!painted("甲") && !painted("乙"))
        select("label")
        waitForColor("乙")
        precondition(!painted("旧") && !painted("oldLabel"))
        precondition(painted("甲") && painted("label") && !painted("auditName") && !painted("INSERTED") && !painted("@limit"))
        select("乙", reverse: true)
        waitForColor("label")
        precondition(!painted("甲") && painted("乙") && !painted("auditName"))
        select("auditName", reverse: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        precondition(!painted("label") && !painted("乙") && !painted("auditName"))
        editor.string = "let x = 42 // return"; document.language = .swift
        delegate.scheduleSyntax(editor: editor, document: document)
        let swiftDeadline = Date().addingTimeInterval(3)
        while Date() < swiftDeadline && editor.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        precondition(editor.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil)
        print("Syntax and SQL highlight integration passed")
    }
}
