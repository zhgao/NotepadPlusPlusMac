import AppKit

enum DocumentPrinting {
    static func operation(text: String, font: NSFont, printInfo: NSPrintInfo) -> NSPrintOperation {
        let info = printInfo.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        let width = max(72, info.paperSize.width - info.leftMargin - info.rightMargin)
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        view.isRichText = false
        view.font = font
        view.textColor = .black
        view.backgroundColor = .white
        view.string = text
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        if let container = view.textContainer, let layout = view.layoutManager {
            container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            container.widthTracksTextView = true
            layout.ensureLayout(for: container)
            let height = max(1, layout.usedRect(for: container).height + view.textContainerOrigin.y * 2)
            view.setFrameSize(NSSize(width: width, height: ceil(height)))
        }
        return NSPrintOperation(view: view, printInfo: info)
    }
}
