import AppKit

extension App {
    func makeWorkspaceBody() -> NSView {
        if let workspaceSplit { return workspaceSplit.view }
        let sidebar = WorkspaceSidebar()
        let editor = NSViewController(); editor.view = tabs
        let split = NSSplitViewController()
        let item = NSSplitViewItem(sidebarWithViewController: sidebar); item.minimumThickness = 200; item.maximumThickness = 420; item.canCollapse = true
        let content = NSSplitViewItem(viewController: editor); content.minimumThickness = 300
        split.addSplitViewItem(item); split.addSplitViewItem(content)
        workspaceSplit = split; workspaceSidebar = sidebar; workspaceSidebarItem = item
        installDocumentList(in: split)
        sidebar.onFileCommand = { [weak self] selection, name in
            _ = try self?.applyWorkspaceCommand(selection, name: name)
        }
        sidebar.onAdd = { [weak self] in self?.openWorkspaceFolder(nil) }
        sidebar.onHide = { [weak self] in self?.setWorkspaceVisible(false) }
        sidebar.onOpen = { [weak self] urls in self?.openDroppedURLs(urls) }
        sidebar.onRootsChanged = { [weak self] urls in self?.workspacePreferences.set(urls.map(\.path), forKey: "workspaceFolders") }
        sidebar.onExpansionChanged = { [weak self] folders in
            self?.workspacePreferences.set(folders, forKey: "workspaceExpandedFolders")
        }
        var pendingWidth = workspacePreferences.double(forKey: "workspaceSidebarWidth")
        sidebar.onLayout = { [weak self, weak split, weak item] in
            guard let self, let split, let item, !item.isCollapsed else { return }
            let width = item.viewController.view.frame.width
            guard width >= item.minimumThickness, width <= item.maximumThickness else { return }
            if pendingWidth.isFinite && pendingWidth > 0 {
                let target = min(item.maximumThickness, max(item.minimumThickness, pendingWidth))
                pendingWidth = 0
                split.splitView.setPosition(target, ofDividerAt: 0)
            } else if self.workspacePreferences.double(forKey: "workspaceSidebarWidth") != width {
                self.workspacePreferences.set(width, forKey: "workspaceSidebarWidth")
            }
        }
        sidebar.onHiddenChanged = { [weak self] enabled in self?.workspacePreferences.set(enabled, forKey: "workspaceShowHidden") }
        sidebar.currentFile = { [weak self] in guard let self, self.documents.indices.contains(self.current) else { return nil }; return self.documents[self.current].url }
        let paths = workspacePreferences.stringArray(forKey: "workspaceFolders") ?? []
        sidebar.setRoots(paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0, isDirectory: true) },
                         expansion: workspacePreferences.dictionary(forKey: "workspaceExpandedFolders") as? [String: [String]] ?? [:])
        sidebar.setShowHidden(workspacePreferences.bool(forKey: "workspaceShowHidden"))
        item.isCollapsed = !workspacePreferences.bool(forKey: "workspaceVisible"); sidebar.setActive(!item.isCollapsed)
        workspaceVisibilityObserver = item.observe(\.isCollapsed, options: [.new]) { [weak self] item, _ in
            self?.synchronizeWorkspaceVisibility(item)
        }
        return split.view
    }
    func setWorkspaceVisible(_ visible: Bool) {
        let replacingTabs = window?.contentView === tabs
        let body = makeWorkspaceBody()
        if replacingTabs { window?.contentView = body }
        workspaceSidebarItem?.isCollapsed = !visible
        if let item = workspaceSidebarItem { synchronizeWorkspaceVisibility(item) }
    }
    private func synchronizeWorkspaceVisibility(_ item: NSSplitViewItem) {
        let visible = !item.isCollapsed
        if workspaceSidebar?.active != visible { workspaceSidebar?.setActive(visible) }
        workspacePreferences.set(visible, forKey: "workspaceVisible")
    }
    @objc func toggleWorkspace(_ sender: Any?) { setWorkspaceVisible(workspaceSidebarItem?.isCollapsed ?? true) }
    @objc func openWorkspaceFolder(_ sender: Any?) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true; panel.prompt = "加入工作区"
        guard panel.runModal() == .OK else { return }; addWorkspaceFolders(panel.urls)
    }
    func addWorkspaceFolders(_ urls: [URL]) { setWorkspaceVisible(true); workspaceSidebar?.addFolders(urls) }
    @objc func openContainingFolderAsWorkspace(_ sender: Any?) { guard documents.indices.contains(current), let url = documents[current].url else { return }; addWorkspaceFolders([url.deletingLastPathComponent()]) }
    @objc func locateFileInWorkspace(_ sender: Any?) { setWorkspaceVisible(true); workspaceSidebar?.locateCurrent(nil) }
    func openDroppedURLs(_ urls: [URL]) {
        var folders: [URL] = [], files: [URL] = []
        for url in urls where url.isFileURL { var directory: ObjCBool = false; if FileManager.default.fileExists(atPath: url.path, isDirectory: &directory), directory.boolValue { folders.append(url) } else { files.append(url) } }
        if !folders.isEmpty { addWorkspaceFolders(folders) }
        guard !files.isEmpty else { return }
        let initial = documents.count == 1 ? startupBlank : nil
        openFiles(files) { [weak self, weak initial] _ in
            // A large file may finish opening after the user has typed or
            // customized the initial tab. Never discard a new or restored tab.
            guard let self, let initial, self.startupBlank === initial else { return }
            self.startupBlank = nil
            guard let index = self.documents.firstIndex(where: { $0 === initial }),
                  initial.url == nil, !initial.dirty, initial.language == .plain,
                  initial.bookmarks.lines.isEmpty, initial.format == .utf8 else { return }
            let editor = self.editors[index]
            guard editor.isEditable, editor.string.isEmpty, !editor.hasMarkedText(),
                  editor.undoManager?.canUndo != true, editor.undoManager?.canRedo != true else { return }
            self.closeDocuments([index], confirming: { _ in true })
        }
    }
}
