import AppKit

@main struct SearchHistoryTests {
    static func main() throws {
        if CommandLine.arguments.count == 1 {
            let suite = "NoteMac.History." + UUID().uuidString
            defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
            for phase in ["write", "read", "cleared"] {
                let child = Process()
                child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
                child.arguments = [phase, suite]
                try child.run()
                child.waitUntilExit()
                precondition(child.terminationStatus == 0, phase)
            }
            return
        }
        _ = NSApplication.shared
        let phase = CommandLine.arguments[1]
        let defaults = UserDefaults(suiteName: CommandLine.arguments[2])!
        let editor = NSTextView(frame: .zero)
        editor.string = "中文42"
        let finder = SearchPanel(defaults: defaults) { editor }
        let folder = FilesSearchPanel(defaults: defaults) { _ in }
        defer { withExtendedLifetime((finder, folder)) {} }
        finder.show()
        folder.show()
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        func controls(_ name: String) -> [NSView] {
            descendants(NSApp.windows.first { $0.title == name }!.contentView!)
        }
        let search = controls("查找与替换"), files = controls("在文件夹中查找")
        func button(_ views: [NSView], _ title: String) -> NSButton {
            views.compactMap { $0 as? NSButton }.first { $0.title == title }!
        }
        let boxes = search.compactMap { $0 as? NSComboBox }
        let fileBoxes = files.compactMap { $0 as? NSComboBox }
        let recent = files.compactMap { $0 as? NSPopUpButton }.first { $0.identifier?.rawValue == "recentSearchDirectories" }!
        let query = boxes[0], replacement = boxes[1]
        let remember = "跨启动保存文字历史"
        if phase == "write" {
            query.stringValue = "private"
            button(search, "下一个").performClick(nil)
            precondition(query.numberOfItems == 1 && defaults.object(forKey: "editorSearch.history.0") == nil)
            button(search, remember).performClick(nil)
            precondition(query.numberOfItems == 0)
            button(search, "正则表达式").performClick(nil)
            button(search, "区分大小写").performClick(nil)
            query.stringValue = #"中文(\d+)"#
            replacement.stringValue = "新$1"
            button(search, "下一个").performClick(nil)
            precondition(replacement.numberOfItems == 0)
            button(search, "全部替换").performClick(nil)
            precondition(editor.string == "新42")
            button(files, remember).performClick(nil)
            button(files, "包含子文件夹").performClick(nil)
            button(files, "全词匹配").performClick(nil)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            folder.setDirectory(root)
            fileBoxes[0].stringValue = "select"
            fileBoxes[1].stringValue = "*.sql"
            button(files, "查找全部").performClick(nil)
        } else if phase == "read" {
            precondition(query.objectValues as? [String] == [#"中文(\d+)"#])
            precondition(replacement.objectValues as? [String] == ["新$1"])
            precondition(button(search, "正则表达式").state == .on && button(search, "区分大小写").state == .on)
            precondition(recent.isEnabled && recent.numberOfItems == 2)
            let item = recent.itemArray[1]
            precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
            precondition(files.compactMap { $0 as? NSTextField }.contains { $0.stringValue == item.title })
            precondition(fileBoxes[0].objectValues as? [String] == ["select"])
            precondition(fileBoxes[1].objectValues as? [String] == ["*.sql"])
            precondition(button(files, "包含子文件夹").state == .off && button(files, "全词匹配").state == .on)
            precondition(button(files, "正则表达式").state == .off)
            query.stringValue = "保留输入"
            button(search, "清空历史").performClick(nil)
            precondition(query.stringValue == "保留输入" && replacement.numberOfItems == 0)
            button(files, remember).performClick(nil)
        } else {
            precondition(!recent.isEnabled && recent.numberOfItems == 1)
            precondition((boxes + fileBoxes).allSatisfy { $0.numberOfItems == 0 })
            precondition(button(search, remember).state == .on && button(files, remember).state == .off)
            let field = NSComboBox()
            let history = SearchHistory(defaults: nil, prefix: "memory", fields: [field], options: [:])
            for i in 0..<23 { field.stringValue = String(i); history.record() }
            field.stringValue = "8"; history.record()
            precondition(field.numberOfItems == 20 && field.objectValues[0] as? String == "8")
            precondition(field.objectValues[1] as? String == "22" && field.objectValues[19] as? String == "3")
            for value in ["é", "e\u{301}", "", String(repeating: "x", count: 4097)] {
                field.stringValue = value
                history.record()
            }
            precondition((field.objectValues[0] as! String).utf8.count == 3)
            precondition((field.objectValues[1] as! String).utf8.count == 2)
        }
        defaults.synchronize()
    }
}
