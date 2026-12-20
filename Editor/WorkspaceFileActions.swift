import AppKit
import Darwin

enum WorkspaceCommand: String, CaseIterable {
    case file = "新建文件…", folder = "新建文件夹…", rename = "重命名…", trash = "移到废纸篓…"

    var creates: Bool { self == .file || self == .folder }
    func accepts(_ node: WorkspaceNode) -> Bool {
        guard node.url != nil else { return false }
        if creates { return node.kind == .folder }
        return node.parent != nil && (node.kind == .folder || node.kind == .file)
    }
}

enum WorkspaceFileError: String, LocalizedError {
    case changed = "项目或路径已变化，请刷新工作区后重试。"
    case root = "项目包含工作区根目录，请先从工作区移除该根目录。"
    case open = "项目关联了已打开的标签，请先保存并关闭相关标签。"
    case busy = "文件正在打开或保存，请稍后重试。"
    var errorDescription: String? { rawValue }
}

// Capture the selected item before presenting a modal dialog. The directory
// watcher, active tab and disk contents can all change while it is open.
struct WorkspaceSelection {
    let command: WorkspaceCommand
    let source: URL
    let folder: Bool
    let stamp: FileStamp
    let node: WorkspaceNode
    let resolved: URL

    init(_ command: WorkspaceCommand, node: WorkspaceNode) throws {
        guard command.accepts(node), let url = node.url else { throw WorkspaceFileError.changed }
        var cursor: WorkspaceNode? = node
        while let item = cursor {
            var info = stat()
            guard let path = item.url?.path, lstat(path, &info) == 0,
                  info.st_mode & S_IFMT == (item.kind == .folder ? S_IFDIR : S_IFREG)
            else { throw WorkspaceFileError.changed }
            cursor = item.parent
        }
        guard let stamp = FileStamp(url.path) else { throw WorkspaceFileError.changed }
        self.command = command
        self.node = node
        self.stamp = stamp
        source = url
        folder = node.kind == .folder
        resolved = url.resolvingSymlinksInPath()
    }

    func destination(_ name: String) throws -> URL {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != ".", name != "..", !name.contains("/"), !name.utf8.contains(0)
        else { throw CocoaError(.fileWriteInvalidFileName) }
        let parent = command.creates ? source : source.deletingLastPathComponent()
        return parent.appendingPathComponent(name, isDirectory: command == .folder || (command == .rename && folder))
    }
}

extension App {
    @discardableResult
    func applyWorkspaceCommand(_ selection: WorkspaceSelection, name: String = "") throws -> URL? {
        let command = selection.command, source = selection.source
        guard let sidebar = workspaceSidebar, sidebar.active,
              sidebar.allNodes.contains(where: { $0 === selection.node }) else { throw WorkspaceFileError.changed }
        let target = command == .trash ? nil : try selection.destination(name)
        let sourcePath = selection.resolved.pathComponents
        let targetPath = target?.resolvingSymlinksInPath().pathComponents
        func includes(_ path: [String], _ candidate: [String]) -> Bool {
            return candidate.count >= path.count && zip(path, candidate).allSatisfy {
                $0.caseInsensitiveCompare($1) == .orderedSame
            }
        }
        func affected(_ url: URL) -> Bool {
            // A link inside a moved folder can point outside it, and vice versa.
            let lexical = url.standardizedFileURL.pathComponents
            if !command.creates && includes(source.pathComponents, lexical) { return true }
            if let target, includes(target.pathComponents, lexical) { return true }
            let candidate = url.resolvingSymlinksInPath().pathComponents
            return (!command.creates && includes(sourcePath, candidate)) || (targetPath.map { includes($0, candidate) } ?? false)
        }
        if sidebar.roots.contains(where: { $0.url.map(affected) == true }) { throw WorkspaceFileError.root }
        if fileOpening.active.map({ affected($0.url) }) == true || fileOpening.queue.contains(where: { affected($0.url) }) {
            throw WorkspaceFileError.busy
        }
        var opened: Document?
        for doc in documents {
            if doc.pendingSave != nil { throw WorkspaceFileError.busy }
            guard [doc.url, doc.diskTargetURL].compactMap({ $0 }).contains(where: affected) else { continue }
            guard command == .rename, !selection.folder, doc.url?.path == source.path,
                  doc.logMonitor == nil, opened == nil else { throw WorkspaceFileError.open }
            opened = doc
        }
        let current = try WorkspaceSelection(command, node: selection.node)
        guard current.resolved == selection.resolved, current.stamp == selection.stamp,
              current.folder == selection.folder else { throw WorkspaceFileError.changed }
        var trashed: NSURL?
        if let target {
            switch command {
            case .file:
                try FileSaveSafety.create(Data(), at: target)
            case .folder:
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
            case .rename:
                if name.utf8.elementsEqual(source.lastPathComponent.utf8) { return source }
                if let opened {
                    try rename(opened, from: source, version: FileSaveSafety.version(at: source), to: name)
                } else if renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) != 0 {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            case .trash: throw WorkspaceFileError.changed
            }
        } else {
            try FileManager.default.trashItem(at: source, resultingItemURL: &trashed)
        }
        sidebar.didChangeWorkspace(selection, target: target)
        if command == .file, let target { sidebar.onOpen([target]) }
        return target ?? (trashed as URL?)
    }
}

extension WorkspaceSidebar {
    @objc func performWorkspaceCommand(_ item: NSMenuItem) {
        guard validateMenuItem(item), let command = WorkspaceCommand(rawValue: item.title),
              let node = outline.item(atRow: outline.selectedRow) as? WorkspaceNode,
              command.accepts(node), let onFileCommand else { return }
        do {
            let selection = try WorkspaceSelection(command, node: node)
            let alert = NSAlert()
            alert.messageText = String(command.rawValue.dropLast())
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
            if command == .trash {
                alert.alertStyle = .warning
                alert.informativeText = "将以下项目及其内容移到系统废纸篓？\n" + selection.source.path
                alert.addButton(withTitle: "取消")
                alert.addButton(withTitle: "移到废纸篓").hasDestructiveAction = true
                guard alert.runModal() == .alertSecondButtonReturn else { return }
            } else {
                alert.informativeText = selection.source.path
                field.stringValue = command == .rename ? node.name : ""
                alert.accessoryView = field
                alert.window.initialFirstResponder = field
                alert.addButton(withTitle: command.creates ? "新建" : "重命名")
                alert.addButton(withTitle: "取消")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try onFileCommand(selection, field.stringValue)
        } catch { NSAlert(error: error).runModal() }
    }
}
