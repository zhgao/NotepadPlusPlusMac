import AppKit

/// Each search panel owns its own lists and privacy setting.
final class SearchHistory: NSObject {
    private let defaults: UserDefaults?
    private let prefix: String
    private let fields: [NSComboBox]
    private let options: [String: NSButton]
    private let remember = NSButton(checkboxWithTitle: "跨启动保存文字历史", target: nil, action: nil)
    private(set) var directories = [String]()
    var directoriesChanged: (() -> Void)?
    private static let limit = 20

    init(defaults: UserDefaults?, prefix: String, fields: [NSComboBox], options: [String: NSButton]) {
        self.defaults = defaults
        self.prefix = prefix
        self.fields = fields
        self.options = options
        super.init()
        remember.target = self
        remember.action = #selector(togglePersistence)
        remember.toolTip = "启用后，将此窗口接下来使用的文字和搜索目录保存在本机偏好设置中。切换时清空历史列表。"
        remember.state = defaults?.bool(forKey: prefix + ".remember") == true ? .on : .off
        if remember.state == .on, let saved = defaults?.stringArray(forKey: prefix + ".paths") {
            directories = saved.prefix(Self.limit).filter { $0.hasPrefix("/") && Self.allowed($0) }
        }
        for (key, button) in options {
            if let saved = defaults?.object(forKey: prefix + "." + key) as? Bool {
                button.state = saved ? .on : .off
            }
            button.target = self
            button.action = #selector(saveOptions)
        }
        for (index, field) in fields.enumerated() {
            field.completes = false
            field.numberOfVisibleItems = 8
            guard remember.state == .on, let list = defaults?.stringArray(forKey: listKey(index)) else { continue }
            for value in list.prefix(Self.limit) where Self.allowed(value) { field.addItem(withObjectValue: value) }
        }
    }

    func controls() -> NSStackView {
        let clear = NSButton(title: "清空历史", target: self, action: #selector(clearLists))
        clear.toolTip = "清除此窗口的历史列表，保留当前输入和查找选项"
        return NSStackView(views: [remember, clear])
    }

    private func listKey(_ index: Int) -> String { prefix + ".history." + String(index) }
    private static func allowed(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.prefix(4097).count <= 4096
    }

    @objc private func saveOptions() {
        for (key, button) in options {
            let name = prefix + "." + key
            let value = button.state == .on
            if defaults?.object(forKey: name) as? Bool != value { defaults?.set(value, forKey: name) }
        }
    }

    @objc private func togglePersistence() {
        clearLists()
        defaults?.set(remember.state == .on, forKey: prefix + ".remember")
    }

    @objc private func clearLists() {
        directories.removeAll()
        defaults?.removeObject(forKey: prefix + ".paths")
        directoriesChanged?()
        for (index, field) in fields.enumerated() {
            let input = field.stringValue
            field.removeAllItems()
            if !field.stringValue.utf8.elementsEqual(input.utf8) { field.stringValue = input }
            defaults?.removeObject(forKey: listKey(index))
        }
    }

    func record(includeSecond: Bool = false, directory: URL? = nil) {
        saveOptions()
        guard !fields[0].stringValue.isEmpty else { return }
        if let path = directory?.path, Self.allowed(path), directories.first?.utf8.elementsEqual(path.utf8) != true {
            directories.removeAll { $0.utf8.elementsEqual(path.utf8) }
            directories.insert(path, at: 0)
            if directories.count > Self.limit { directories.removeLast() }
            if remember.state == .on { defaults?.set(directories, forKey: prefix + ".paths") }
            directoriesChanged?()
        }
        for (index, field) in fields.enumerated() where index == 0 || includeSecond {
            let input = field.stringValue
            guard Self.allowed(input) else { continue }
            // Swift String equality folds canonically equivalent Unicode.
            // Preserve distinct sequences for literal and regex searches.
            let list = field.objectValues.compactMap { $0 as? String }
            if list.first?.utf8.elementsEqual(input.utf8) == true { continue }
            if let old = list.firstIndex(where: { $0.utf8.elementsEqual(input.utf8) }) {
                field.removeItem(at: old)
            }
            field.insertItem(withObjectValue: input, at: 0)
            if field.numberOfItems > Self.limit { field.removeItem(at: Self.limit) }
            if !field.stringValue.utf8.elementsEqual(input.utf8) { field.stringValue = input }
            if remember.state == .on { defaults?.set(field.objectValues, forKey: listKey(index)) }
        }
    }
}
