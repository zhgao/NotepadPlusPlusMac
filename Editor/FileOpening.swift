import AppKit

struct PreparedFile {
    let data: Data
    let text: String
    let format: TextFileCodec.Format
    let warning: String?

    init(data: Data, preferred: TextFileCodec.Format?) throws {
        self.data = data
        if let preferred, let decoded = TextFileCodec.decode(data, as: preferred),
           TextFileCodec.encode(decoded, format: preferred) == data {
            text = decoded
            format = preferred
        } else if preferred == nil, let detected = TextFileCodec.decode(data) {
            (text, format) = detected
        } else {
            throw NSError(domain: "NoteMac", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法无损读取文件，请在“编码 → 按编码打开文件”中指定匹配的编码和 BOM。"])
        }
        warning = TextFileCodec.warning(for: data, format: format)
    }
}

// Only one decoded file can be waiting for AppKit, even on a large multi-file drop.
final class FileOpening {
    final class Request {
        let url: URL
        let preferred: TextFileCodec.Format?
        let opened: ((Int) -> Void)?
        init(_ url: URL, _ preferred: TextFileCodec.Format?, _ opened: ((Int) -> Void)?) {
            self.url = url
            self.preferred = preferred
            self.opened = opened
        }
    }
    var queue = ArraySlice<Request>()
    var active: Request?
    let worker = DispatchQueue(label: "NoteMac.open", qos: .userInitiated)
}

extension App {
    @objc func cancelOpening(_ sender: Any?) {
        fileOpening.queue = []
        fileOpening.active = nil
        updateStatus()
    }

    func openFiles(_ urls: [URL], preferred: TextFileCodec.Format? = nil, opened: ((Int) -> Void)? = nil) {
        fileOpening.queue.append(contentsOf: urls.map { FileOpening.Request($0, preferred, opened) })
        processFileQueue()
    }

    private func processFileQueue() {
        while fileOpening.active == nil, let request = fileOpening.queue.popFirst() {
            fileOpening.active = request
            let url = request.url
            do {
                guard url.isFileURL else { throw NSError(domain: "NoteMac", code: 3, userInfo: [NSLocalizedDescriptionKey: "只支持打开本地文件。"]) }
                let target = url.standardizedFileURL.resolvingSymlinksInPath()
                if let index = documents.firstIndex(where: { $0.diskTargetURL == target }) {
                    tabs.selectTabViewItem(at: index)
                    window.makeKeyAndOrderFront(nil)
                    window.makeFirstResponder(editors[index])
                    noteRecentFile(url)
                    request.opened?(index)
                } else {
                    let properties = try target.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard properties.isRegularFile == true else { throw NSError(domain: "NoteMac", code: 4, userInfo: [NSLocalizedDescriptionKey: "请选择普通文本文件。"]) }
                    if (properties.fileSize ?? Int.max) >= 256 * 1024 {
                        updateStatus()
                        let preferred = request.preferred
                        fileOpening.worker.async { [weak self, weak request] in
                            guard request != nil else { return }
                            let result = Result { try PreparedFile(data: Data(contentsOf: target), preferred: preferred) }
                            DispatchQueue.main.async { [weak self, weak request] in
                                guard let self, let request, self.fileOpening.active === request else { return }
                                do {
                                    let file = try result.get()
                                    guard url.standardizedFileURL.resolvingSymlinksInPath() == target else {
                                        throw NSError(domain: "NoteMac", code: 5, userInfo: [NSLocalizedDescriptionKey: "打开时文件路径已改变，请重新打开。"])
                                    }
                                    if let index = self.documents.firstIndex(where: { $0.diskTargetURL == target }) {
                                        self.tabs.selectTabViewItem(at: index)
                                    } else {
                                        self.installFile(file, url: url, canonical: target)
                                    }
                                    request.opened?(self.current)
                                } catch { NSAlert(error: error).runModal() }
                                if self.fileOpening.active === request { self.fileOpening.active = nil }
                                self.processFileQueue()
                            }
                        }
                        return
                    }
                    let file = try PreparedFile(data: Data(contentsOf: target), preferred: request.preferred)
                    installFile(file, url: url, canonical: target)
                    request.opened?(current)
                }
            } catch { NSAlert(error: error).runModal() }
            if fileOpening.active === request { fileOpening.active = nil }
        }
        if fileOpening.queue.isEmpty { fileOpening.queue = [] }
        updateStatus()
    }
}
