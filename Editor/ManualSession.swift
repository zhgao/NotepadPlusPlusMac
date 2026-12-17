import AppKit

// Windows-compatible file list with optional Mac editor state. Never store
// recovery contents or follow a Windows backupFilePath from an imported file.
struct ManualSession {
    struct Entry {
        let url: URL
        let state: SavedSession.Item
        let windows: Bool
    }
    var entries = [Entry]()
    var selected: Int?
    var skipped = 0
    static let maxBytes = 16 * 1024 * 1024

    static func encode(_ session: SavedSession, at url: URL) throws -> Data {
        let root = XMLElement(name: "NotepadPlus")
        func child(_ name: String, _ parent: XMLElement, _ attributes: [String: String]) -> XMLElement {
            let element = XMLElement(name: name)
            element.setAttributesWith(attributes)
            parent.addChild(element)
            return element
        }
        let node = child("Session", root, ["activeView": "0"])
        let selected = session.items.firstIndex { $0.path == session.selectedPath } ?? 0
        let view = child("mainView", node, ["activeIndex": String(selected)])
        let base = url.deletingLastPathComponent().path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        for var item in session.items {
            guard !item.path.isEmpty, item.draft == nil else { throw CocoaError(.fileWriteUnknown) }
            let filename = item.path.hasPrefix(prefix) ? String(item.path.dropFirst(prefix.count)) : item.path
            let marks = item.bookmarks ?? []
            // Store the path only once, so moving a session and its folder
            // together also moves the target of the Mac state.
            item.path = ""
            let state = try JSONEncoder().encode(item).base64EncodedString()
            let file = child("File", view, ["filename": filename, "lang": item.language,
                "userReadOnly": item.readOnly == true ? "yes" : "no", "macState": state])
            for line in marks { _ = child("Mark", file, ["line": String(line)]) }
        }
        _ = child("subView", node, ["activeIndex": "0"])
        let xml = XMLDocument(rootElement: root)
        xml.characterEncoding = "UTF-8"
        let data = xml.xmlData(options: [.nodePrettyPrint])
        guard data.count <= maxBytes else { throw CocoaError(.fileWriteOutOfSpace) }
        return data
    }

    static func read(_ url: URL) throws -> ManualSession {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, let size = info.fileSize, size <= maxBytes else {
            throw CocoaError(.fileReadTooLarge)
        }
        let data = try Data(contentsOf: url)
        guard data.count <= maxBytes, let text = String(data: data, encoding: .utf8),
              !text.utf8.contains(0), !text.contains("<!DOCTYPE"), !text.contains("<!ENTITY") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let xml = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        guard let root = xml.rootElement(), root.name == "NotepadPlus",
              let session = root.elements(forName: "Session").first else { throw CocoaError(.fileReadCorruptFile) }
        var result = ManualSession()
        let activeView = session.attribute(forName: "activeView")?.stringValue == "1" ? "subView" : "mainView"
        for name in ["mainView", "subView"] {
            guard let view = session.elements(forName: name).first else { continue }
            let active = Int(view.attribute(forName: "activeIndex")?.stringValue ?? "") ?? 0
            for (position, file) in view.elements(forName: "File").enumerated() {
                func attribute(_ key: String) -> String? { file.attribute(forName: key)?.stringValue }
                let payload = attribute("macState")
                let raw = attribute("filename") ?? ""
                let path = payload == nil ? raw.replacingOccurrences(of: "\\", with: "/") : raw
                guard !path.isEmpty, !path.hasPrefix("//"), !path.hasPrefix("~"),
                      !path.contains("://"), path.dropFirst().first != ":" else {
                    result.skipped += 1
                    continue
                }
                let target = URL(fileURLWithPath: path, relativeTo: url.deletingLastPathComponent()).absoluteURL.standardizedFileURL
                let marks = file.elements(forName: "Mark").compactMap { Int($0.attribute(forName: "line")?.stringValue ?? "") }
                let state: SavedSession.Item
                if let payload {
                    guard let bytes = Data(base64Encoded: payload),
                          let decoded = try? JSONDecoder().decode(SavedSession.Item.self, from: bytes),
                          decoded.draft == nil else { throw CocoaError(.fileReadCorruptFile) }
                    state = decoded
                } else {
                    var imported = SavedSession.Item(path: path, cursor: 0, language: attribute("lang") ?? "", bookmarks: marks)
                    imported.readOnly = ["yes", "1", "true"].contains(attribute("userReadOnly") ?? "")
                    state = imported
                }
                if name == activeView && position == active { result.selected = result.entries.count }
                result.entries.append(Entry(url: target, state: state, windows: payload == nil))
            }
        }
        return result
    }
}

extension App {
    @objc func saveSessionFile(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "工作会话.session"
        panel.message = "只记录已有路径的文件和编辑位置。未命名标签和未保存的文字不会写入会话。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try writeManualSession(to: url) }
        catch { NSAlert(error: error).runModal() }
    }

    func writeManualSession(to url: URL) throws {
        let target = try FileSaveSafety.destination(for: url, expected: nil)
        guard !documents.contains(where: { $0.diskTargetURL == target || $0.url == url }) else {
            throw NSError(domain: "NoteMac", code: 10, userInfo: [NSLocalizedDescriptionKey: "不能用会话覆盖已打开的文档。"])
        }
        let version = try FileSaveSafety.version(at: target)
        let snapshot = sessionSnapshot(includingDrafts: false)
        guard !snapshot.items.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        let data = try ManualSession.encode(snapshot, at: target)
        _ = try FileSaveSafety.destination(for: url, expected: target)
        try FileSaveSafety.write(data, to: target, expected: version)
    }

    @objc func loadSessionFile(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.message = "选择可信的会话文件。将追加打开其中的文件，保留当前标签和未保存内容。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadManualSession(url) { result in
            switch result {
            case .failure(let error): NSAlert(error: error).runModal()
            case .success(let skipped) where skipped > 0:
                let alert = NSAlert()
                alert.messageText = "部分会话文件无法打开"
                alert.informativeText = "跳过 \(skipped) 个路径不可用、文件不存在或编码不匹配的条目。"
                alert.runModal()
            default: break
            }
        }
    }

    func loadManualSession(_ url: URL, completion: @escaping (Result<Int, Error>) -> Void) {
        let request = FileOpening.Request(url, nil, nil)
        request.sessionJob = { [weak self] request in
            guard let self else { return }
            self.updateStatus()
            self.fileOpening.worker.async { [weak self, weak request] in
                let result = Result { try ManualSession.read(url) }
                DispatchQueue.main.async { [weak self, weak request] in
                    guard let self, let request, self.fileOpening.active === request else { return }
                    switch result {
                    case .failure(let error):
                        self.fileOpening.active = nil
                        completion(.failure(error))
                        self.processFileQueue()
                    case .success(let session):
                        let load = SessionLoad(session, completion: completion)
                        load.advance(self, request)
                    }
                }
            }
        }
        fileOpening.queue.append(request)
        processFileQueue()
    }
}

// Install one document at a time on the main thread. The file-opening queue
// owns the request, so cancelling it also invalidates outstanding reads.
private final class SessionLoad {
    private let session: ManualSession
    private let completion: (Result<Int, Error>) -> Void
    private var position = 0
    private var selected: UUID?
    private var skipped: Int

    init(_ session: ManualSession, completion: @escaping (Result<Int, Error>) -> Void) {
        self.session = session
        self.completion = completion
        skipped = session.skipped
    }

    func advance(_ app: App, _ request: FileOpening.Request) {
        guard app.fileOpening.active === request else { return }
        guard session.entries.indices.contains(position) else {
            if let selected, let index = app.documents.firstIndex(where: { $0.id == selected }) {
                app.tabs.selectTabViewItem(at: index)
                app.window.makeFirstResponder(app.editors[index])
            }
            app.fileOpening.active = nil
            app.refresh()
            completion(.success(skipped))
            app.processFileQueue()
            return
        }
        let entry = session.entries[position], url = entry.url
        app.fileOpening.worker.async { [weak app, weak request] in
            guard request != nil else { return }
            let target = url.resolvingSymlinksInPath()
            let prepared = Result { () throws -> (PreparedFile, Bool) in
                guard try target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                let data = try Data(contentsOf: target)
                let matches = entry.state.bookmarkFingerprint.map { SessionFingerprint.of(data) == $0 } ?? false
                let preferred = matches ? entry.state.encoding.flatMap(TextFileCodec.Format.init(rawValue:)) : nil
                return (try PreparedFile(data: data, preferred: preferred), matches)
            }
            DispatchQueue.main.async { [weak app, weak request] in
                guard let app, let request, app.fileOpening.active === request else { return }
                let index: Int?
                if let existing = app.documents.firstIndex(where: { $0.diskTargetURL == target }) {
                    index = existing
                } else if let (file, matches) = try? prepared.get(), url.resolvingSymlinksInPath() == target {
                    app.installFile(file, url: url, canonical: target)
                    let i = app.current
                    if let language = SyntaxLanguage(rawValue: entry.state.language) {
                        app.documents[i].language = language
                        app.applyIndentationStyle(to: app.editors[i])
                        app.scheduleSyntax(editor: app.editors[i], document: app.documents[i])
                    }
                    app.restoreEditorState(entry.state, at: i, matchingText: matches || entry.windows)
                    index = i
                } else {
                    self.skipped += 1
                    index = nil
                }
                if self.session.selected == self.position, let index { self.selected = app.documents[index].id }
                self.position += 1
                self.advance(app, request)
            }
        }
    }
}
