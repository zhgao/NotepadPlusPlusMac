import AppKit

final class ColumnEditorPanel: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 550, height: 470), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let mode = NSPopUpButton(), text = NSTextField(), initial = NSTextField(string: "1"), step = NSTextField(string: "1"), repeats = NSTextField(string: "1")
    let radix = NSPopUpButton(), leading = NSPopUpButton(), uppercaseHex = NSButton(checkboxWithTitle: "十六进制使用 A–F", target: nil, action: nil)
    let message = NSTextField(wrappingLabelWithString: ""), previewButton = NSButton(title: "预览", target: nil, action: nil), insertButton = NSButton(title: "插入", target: nil, action: nil)
    struct State: Codable, Equatable {
        var mode = 0, text = "", initial = "1", step = "1", repeats = "1"
        var radix = 10, leading = 0, uppercaseHex = true
        static func load(from defaults: UserDefaults) -> State {
            guard let data = defaults.data(forKey: "columnEditorState"), let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
            return state
        }
        func save(to defaults: UserDefaults) {
            var saved = self
            if saved.text.utf16.count > 64_000 { saved.text = "" }
            if saved.initial.utf16.count > 128 { saved.initial = "1" }
            if saved.step.utf16.count > 128 { saved.step = "1" }
            if saved.repeats.utf16.count > 128 { saved.repeats = "1" }
            if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: "columnEditorState") }
        }
    }
    var state: State { State(mode: mode.indexOfSelectedItem, text: text.stringValue, initial: initial.stringValue, step: step.stringValue, repeats: repeats.stringValue, radix: ColumnEditor.Radix.allCases[radix.indexOfSelectedItem].rawValue, leading: leading.indexOfSelectedItem, uppercaseHex: uppercaseHex.state == .on) }
    func restore(_ state: State) {
        mode.selectItem(at: state.mode == 1 ? 1 : 0); text.stringValue = state.text
        initial.stringValue = state.initial; step.stringValue = state.step; repeats.stringValue = state.repeats
        previousRadix = ColumnEditor.Radix(rawValue: state.radix) ?? .decimal
        radix.selectItem(at: ColumnEditor.Radix.allCases.firstIndex(of: previousRadix)!)
        leading.selectItem(at: ColumnEditor.Leading(rawValue: state.leading)?.rawValue ?? 0)
        uppercaseHex.state = state.uppercaseHex ? .on : .off
        optionsChanged(nil)
    }
    var onClose: (() -> Void)?
    let worker = LatestWorkQueue()
    private let source: String, selections: [MultiSelection.Selection], tabWidth: Int
    private var cached: (ColumnEditor.Configuration, ColumnEditor.Prepared)?
    private var cancellation: SearchCancellation?
    private var generation = 0, previousRadix: ColumnEditor.Radix = .decimal
    private(set) var isPreparing = false
    var onApply: (ColumnEditor.Prepared) -> String?
    init(source: String, selections: [MultiSelection.Selection], tabWidth: Int, onApply: @escaping (ColumnEditor.Prepared) -> String?) {
        self.source = source; self.selections = selections; self.tabWidth = tabWidth; self.onApply = onApply
        super.init()
        panel.title = "列编辑器"; panel.isReleasedWhenClosed = false; panel.delegate = self
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        let explicit = selections.count > 1 || selections.contains { $0.columns != nil }
        let scope = NSTextField(wrappingLabelWithString: explicit ? "范围：当前多选区，按文档顺序逐处替换" : "范围：从当前光标列插入至文档末尾，短行补齐空格")
        scope.widthAnchor.constraint(equalToConstant: 490).isActive = true; stack.addArrangedSubview(scope)
        mode.addItems(withTitles: ["插入文本", "插入编号"]); mode.target = self; mode.action = #selector(modeChanged(_:))
        radix.addItems(withTitles: ColumnEditor.Radix.allCases.map(\.title)); radix.target = self; radix.action = #selector(radixChanged(_:))
        leading.addItems(withTitles: ColumnEditor.Leading.allCases.map(\.title)); leading.target = self; leading.action = #selector(optionsChanged(_:))
        uppercaseHex.state = .on; uppercaseHex.target = self; uppercaseHex.action = #selector(optionsChanged(_:))
        for (field, id) in [(text, "columnText"), (initial, "columnInitial"), (step, "columnStep"), (repeats, "columnRepeat")] {
            field.identifier = NSUserInterfaceItemIdentifier(id); field.delegate = self
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
        }
        text.placeholderString = "每处插入相同文本"
        for (title, view) in [("模式：", mode as NSView), ("文本：", text), ("起始值：", initial), ("增量：", step), ("重复次数：", repeats), ("进制：", radix), ("宽度补齐：", leading)] {
            let label = NSTextField(labelWithString: title); label.widthAnchor.constraint(equalToConstant: 92).isActive = true
            stack.addArrangedSubview(NSStackView(views: [label, view]))
        }
        stack.addArrangedSubview(uppercaseHex)
        message.heightAnchor.constraint(greaterThanOrEqualToConstant: 42).isActive = true
        message.maximumNumberOfLines = 3; message.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        message.widthAnchor.constraint(equalToConstant: 490).isActive = true
        stack.addArrangedSubview(message)
        previewButton.target = self; previewButton.action = #selector(preview(_:))
        insertButton.target = self; insertButton.action = #selector(insert(_:)); insertButton.keyEquivalent = "\r"
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancel(_:))); cancel.keyEquivalent = "\u{1b}"
        stack.addArrangedSubview(NSStackView(views: [previewButton, cancel, insertButton])); panel.contentView = stack
        updateControls()
    }
    func show(attachedTo parent: NSWindow) { parent.beginSheet(panel); panel.makeFirstResponder(mode.indexOfSelectedItem == 0 ? text : initial) }
    private func updateControls() {
        let numbers = mode.indexOfSelectedItem == 1
        text.isEnabled = !numbers
        for field in [initial, step, repeats] { field.isEnabled = numbers }
        radix.isEnabled = numbers; leading.isEnabled = numbers
        uppercaseHex.isEnabled = numbers && ColumnEditor.Radix.allCases[radix.indexOfSelectedItem] == .hexadecimal
    }
    func configuration() throws -> ColumnEditor.Configuration {
        if mode.indexOfSelectedItem == 0 { return .text(text.stringValue) }
        let base = ColumnEditor.Radix.allCases[radix.indexOfSelectedItem]
        return .numbers(ColumnEditor.Numbers(initial: try ColumnEditor.parse(initial.stringValue, radix: base, field: "起始值", empty: 0), step: try ColumnEditor.parse(step.stringValue, radix: base, field: "增量", empty: 0), repeatCount: try ColumnEditor.parse(repeats.stringValue, radix: base, field: "重复次数", empty: 1), radix: base, leading: ColumnEditor.Leading.allCases[leading.indexOfSelectedItem], uppercaseHex: uppercaseHex.state == .on))
    }
    private func invalidate() { generation += 1; cancellation?.cancel(); worker.invalidate(); cached = nil; isPreparing = false; previewButton.isEnabled = true; insertButton.isEnabled = true }
    @objc func optionsChanged(_ sender: Any?) { invalidate(); message.stringValue = ""; updateControls() }
    @objc func modeChanged(_ sender: Any?) { optionsChanged(sender); panel.makeFirstResponder(mode.indexOfSelectedItem == 0 ? text : initial) }
    @objc func radixChanged(_ sender: Any?) {
        let next = ColumnEditor.Radix.allCases[radix.indexOfSelectedItem]
        for field in [initial, step, repeats] {
            if let value = Int64(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), radix: previousRadix.rawValue) { field.stringValue = String(value, radix: next.rawValue, uppercase: uppercaseHex.state == .on) }
        }
        previousRadix = next; optionsChanged(sender)
    }
    func controlTextDidChange(_ notification: Notification) { optionsChanged(nil) }
    @objc func preview(_ sender: Any?) { panel.makeFirstResponder(nil); prepare(applying: false) }
    @objc func insert(_ sender: Any?) { panel.makeFirstResponder(nil); prepare(applying: true) }
    private func prepare(applying: Bool) {
        let config: ColumnEditor.Configuration
        do { config = try configuration() } catch { message.stringValue = error.localizedDescription; return }
        if applying, let cached, cached.0 == config { apply(cached.1); return }
        invalidate(); let run = generation, token = SearchCancellation(); cancellation = token
        isPreparing = true; previewButton.isEnabled = false; insertButton.isEnabled = false; message.stringValue = "正在准备…"
        let source = source, selections = selections, width = tabWidth
        worker.submit(after: 0) { [weak self] in
            let result = Result { try ColumnEditor.prepare(source, selections: selections, configuration: config, tabWidth: width, cancellation: token) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == run, !token.isCancelled else { return }
                self.isPreparing = false; self.previewButton.isEnabled = true; self.insertButton.isEnabled = true
                switch result {
                case .failure(let error): self.message.stringValue = error.localizedDescription
                case .success(let prepared):
                    self.cached = (config, prepared)
                    self.message.stringValue = "共 \(prepared.count) 处；前 \(prepared.sample.count) 项：\n" + prepared.sample.joined(separator: " | ")
                    if applying { self.apply(prepared) }
                }
            }
        }
    }
    private func apply(_ prepared: ColumnEditor.Prepared) {
        if let error = onApply(prepared) { message.stringValue = error; return }
        close()
    }
    func close() { invalidate(); panel.makeFirstResponder(nil); if let parent = panel.sheetParent { parent.endSheet(panel) }; panel.orderOut(nil); onClose?() }
    @objc func cancel(_ sender: Any?) { close() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { close(); return false }
}
