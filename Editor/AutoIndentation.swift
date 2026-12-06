import Foundation

enum AutoIndentation {
    static func insertion(in text: NSString, at position: Int, enabled: Bool) -> String? {
        guard position != NSNotFound, position >= 0, position <= text.length else { return nil }
        var start = 0, end = 0, contentsEnd = 0
        text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
        let prefix = text.substring(with: NSRange(location: start, length: min(position, contentsEnd) - start))
        let indentation = enabled ? String(prefix.prefix { $0 == " " || $0 == "\t" }) : ""
        var separator = text.substring(with: NSRange(location: contentsEnd, length: end - contentsEnd))
        if separator.isEmpty && start > 0 {
            if text.character(at: start - 1) == 10 {
                separator = start > 1 && text.character(at: start - 2) == 13 ? "\r\n" : "\n"
            } else if text.character(at: start - 1) == 13 { separator = "\r" }
        }
        if separator.isEmpty { separator = "\n" }
        return separator + indentation
    }
}
