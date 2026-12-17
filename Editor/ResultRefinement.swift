import AppKit

protocol RefinableHit {
    associatedtype Key: Hashable
    var sourceKey: Key { get }
    var line: Int { get }
    var digest: Data { get }
    func replacingMatch(_ range: NSRange, line: Int, preview: String) -> Self
}

extension BufferSearch.Hit: RefinableHit {
    var sourceKey: UUID { documentID }
    func replacingMatch(_ range: NSRange, line: Int, preview: String) -> Self {
        Self(documentID: documentID, title: title, range: range, line: line, preview: preview, digest: digest)
    }
}

extension FileSearchHit: RefinableHit {
    var sourceKey: URL { url }
    func replacingMatch(_ range: NSRange, line: Int, preview: String) -> Self {
        Self(url: url, line: line, preview: preview, range: range, digest: digest, preferred: preferred)
    }
}

struct ResultQuery {
    let term: String
    let options: SearchOptions
    let linesOnly: Bool

    struct Report<Hit> {
        var hits: [Hit] = []
        var skipped = 0
        var truncated = false
    }

    func search<H: RefinableHit>(_ parent: [H], load: (H.Key) -> String?,
                                 token: SearchCancellation, limit: Int = 10_000) throws -> Report<H> {
        let expression = try SearchEngine.expression(term, options: options)
        var report = Report<H>()
        let groups = Dictionary(grouping: parent, by: \.sourceKey)
        var visited = Set<H.Key>()
        for hit in parent {
            if token.isCancelled || report.truncated { break }
            guard visited.insert(hit.sourceKey).inserted else { continue }
            guard let source = load(hit.sourceKey), FilesSearch.digest(source) == hit.digest else {
                report.skipped += 1
                continue
            }
            let metrics = TextMetrics(source), text = source as NSString
            // Search each distinct matching line once, even when the parent
            // contains many occurrences on that line. Never search the preview.
            let lines = linesOnly ? Set(groups[hit.sourceKey]!.map(\.line)).sorted() : [0]
            for line in lines {
                if token.isCancelled || report.truncated { break }
                let scope: NSRange
                if line == 0 {
                    scope = NSRange(location: 0, length: text.length)
                } else {
                    let start = metrics.starts[line - 1]
                    var end = line < metrics.starts.count ? metrics.starts[line] : text.length
                    while end > start && [10, 13].contains(text.character(at: end - 1)) { end -= 1 }
                    scope = NSRange(location: start, length: end - start)
                }
                expression.enumerateMatches(in: source, options: .reportProgress, range: scope) { match, _, stop in
                    if token.isCancelled { stop.pointee = true; return }
                    guard let match else { return }
                    guard report.hits.count < limit else { report.truncated = true; stop.pointee = true; return }
                    let number = metrics.lineNumber(at: match.range.location)
                    let start = max(metrics.starts[number - 1], match.range.location - 80)
                    let end = number < metrics.starts.count ? metrics.starts[number] : text.length
                    let range = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: min(300, end - start)))
                    let preview = (start > metrics.starts[number - 1] ? "…" : "") +
                        text.substring(with: range).trimmingCharacters(in: .newlines) + (NSMaxRange(range) < end ? "…" : "")
                    report.hits.append(hit.replacingMatch(match.range, line: number, preview: preview))
                }
            }
        }
        return report
    }
}

final class ResultRefinement<H: RefinableHit>: NSObject {
    typealias Loader = (H.Key) -> String?
    private let worker = LatestWorkQueue()
    private var pending: SearchCancellation?
    private var parents: [([H], String)] = []
    private(set) var hits: [H] = []
    var makeLoader: () -> Loader = { { _ in nil } }
    var changed: () -> Void = {}
    private let term = NSTextField()
    private let lines = NSButton(checkboxWithTitle: "仅命中行", target: nil, action: nil)
    private let regex = NSButton(checkboxWithTitle: "正则", target: nil, action: nil)
    private let exact = NSButton(checkboxWithTitle: "区分大小写", target: nil, action: nil)
    private let whole = NSButton(checkboxWithTitle: "全词", target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private lazy var run = NSButton(title: "结果内查找", target: self, action: #selector(start))
    private lazy var back = NSButton(title: "返回上层", target: self, action: #selector(restore))
    private lazy var stop = NSButton(title: "取消细查", target: self, action: #selector(cancel))

    func install(in stack: NSStackView, table: NSTableView) {
        term.identifier = NSUserInterfaceItemIdentifier("resultQuery")
        term.placeholderString = "在已有结果中查找"
        term.widthAnchor.constraint(greaterThanOrEqualToConstant: 165).isActive = true
        term.target = self; term.action = #selector(start)
        lines.state = .on
        lines.toolTip = "取消勾选后查找命中文档的全文"
        status.lineBreakMode = .byTruncatingMiddle
        stack.addArrangedSubview(NSStackView(views: [term, lines, regex, exact, whole, run, back, stop]))
        stack.addArrangedSubview(status)
        status.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -24).isActive = true
        let menu = NSMenu()
        let item = menu.addItem(withTitle: "在这些结果中查找…", action: #selector(focus), keyEquivalent: "")
        item.target = self
        table.menu = menu
        reset([])
    }

    @objc private func focus() { term.window?.makeFirstResponder(term) }
    @objc func cancel() {
        pending?.cancel(); pending = nil; worker.invalidate()
        stop.isEnabled = false
        run.isEnabled = !hits.isEmpty
        back.isEnabled = !parents.isEmpty
        for control in [regex, exact, whole, lines] { control.isEnabled = true }
        term.isEnabled = true
    }

    func reset(_ newHits: [H]) {
        parents.removeAll()
        hits = newHits
        status.stringValue = ""
        cancel()
        changed()
    }

    @objc private func restore() {
        guard let previous = parents.popLast() else { return }
        hits = previous.0; status.stringValue = previous.1
        cancel()
        changed()
    }

    @objc private func start() {
        guard !hits.isEmpty, pending == nil else { return }
        let query = ResultQuery(term: term.stringValue, options: SearchOptions(regex: regex.state == .on,
            caseSensitive: exact.state == .on, wholeWord: whole.state == .on), linesOnly: lines.state == .on)
        let token = SearchCancellation(), source = hits, load = makeLoader()
        pending = token
        run.isEnabled = false; stop.isEnabled = true
        for control in [regex, exact, whole, lines] { control.isEnabled = false }
        term.isEnabled = false
        worker.submit(after: 0) { [weak self] in
            let result = Result { try query.search(source, load: load, token: token) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pending === token else { return }
                switch result {
                case .failure(let error):
                    self.status.stringValue = "细查失败，保留原结果：" + error.localizedDescription
                case .success(let report):
                    self.parents.append((source, self.status.stringValue))
                    if self.parents.count > 20 { self.parents.remove(at: 1) }
                    self.hits = report.hits
                    let scope = query.linesOnly ? "命中行" : "命中文档全文"
                    self.status.stringValue = "\(scope)查找“\(query.term)”找到 \(report.hits.count) 处，跳过已更改或不可用文档 \(report.skipped) 个" + (report.truncated ? "，已达结果上限" : "")
                    self.changed()
                }
                self.cancel()
            }
        }
    }
}
