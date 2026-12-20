import AppKit

final class DocumentTabView: NSTabView {
    var context: ((Int) -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let item = tabViewItem(at: convert(event.locationInWindow, from: nil)) else { return super.menu(for: event) }
        return context?(indexOfTabViewItem(item))
    }
    var onReorder: ((Int, Int) -> Void)?
    var onDropURLs: (([URL]) -> Void)?
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { super.init(coder: coder); registerForDraggedTypes([.fileURL]) }
    static func droppedFileURLs(from board: NSPasteboard) -> [URL] { guard board.availableType(from: [.fileURL]) != nil else { return [] }; return (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? [] }
    static func fileOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSourceOperationMask.contains(.copy),
              sender.draggingPasteboard.availableType(from: [.fileURL]) != nil else { return [] }
        return .copy
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDropURLs == nil ? [] : Self.fileOperation(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard Self.fileOperation(sender) == .copy, let onDropURLs else { return false }
        let urls = Self.droppedFileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onDropURLs(urls)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard let item = tabViewItem(at: start), let window else {
            super.mouseDown(with: event)
            return
        }
        selectTabViewItem(item)
        var dragged = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let point = convert(next.locationInWindow, from: nil)
            if hypot(point.x - start.x, point.y - start.y) >= 4 { dragged = true }
            if next.type == .leftMouseUp {
                if dragged, let target = tabViewItem(at: point), target !== item {
                    onReorder?(indexOfTabViewItem(item), indexOfTabViewItem(target))
                }
                return
            }
        }
    }
}
