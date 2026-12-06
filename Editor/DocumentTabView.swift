import AppKit

final class DocumentTabView: NSTabView {
    var onReorder: ((Int, Int) -> Void)?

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
