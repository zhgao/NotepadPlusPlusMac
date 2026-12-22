import AppKit

protocol BookmarkClipboard: AnyObject {
    var changeCount: Int { get }
    func readString() -> String?
    func writeString(_ value: String) -> Bool
}

final class SystemBookmarkClipboard: BookmarkClipboard {
    private let pasteboard: NSPasteboard
    init(_ pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }
    var changeCount: Int { pasteboard.changeCount }
    func readString() -> String? { pasteboard.string(forType: .string) }
    func writeString(_ value: String) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(value, forType: .string)
    }
}
