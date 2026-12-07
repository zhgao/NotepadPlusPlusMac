import Foundation
@main struct Tests {
    static func transformed(_ text: String, _ operation: BlankOperations.Operation, selection: NSRange = NSRange(location: 0, length: 0), width: Int = 4) -> String {
        guard let edit = BlankOperations.edit(text, selection: selection, operation: operation, tabWidth: width) else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }
    static func main() {
        precondition(transformed("\tx\t\r\n  y \r\tz\n", .trimLeading) == "x\t\r\ny \rz\n")
        precondition(transformed("\tx\t\r\n  y \r\tz\n", .trimTrailing) == "\tx\r\n  y\r\tz\n")
        precondition(transformed("  x  \n\t \r\n  y  ", .trimBoth) == "x\n\r\ny")
        let selected = BlankOperations.edit("  x  \r\n  y  ", selection: NSRange(location: 2, length: 1), operation: .trimBoth, tabWidth: 4)!
        precondition(("  x  \r\n  y  " as NSString).replacingCharacters(in: selected.range, with: selected.replacement) == "x\r\n  y  ")
        precondition(selected.selection == NSRange(location: 0, length: 1))
        precondition(transformed("  x \n  y \n  z ", .trimBoth, selection: NSRange(location: 0, length: 5)) == "x\n  y \n  z ")
        precondition(transformed("a\r\nb\rc\n", .eolToSpace) == "a b c ")
        precondition(transformed("  a \r\n b  \rc\n", .trimBothAndEOL) == "a b c ")
        precondition(transformed("a\r\nb", .eolToSpace, selection: NSRange(location: 1, length: 1)) == "a\r\nb")
        precondition(transformed("a\r\nb\nc", .eolToSpace, selection: NSRange(location: 1, length: 3)) == "a b\nc")
        precondition(transformed("\tA\tB\t\n", .tabsToSpaces) == "    A   B   \n")
        precondition(transformed("ab\tcd\t", .tabsToSpaces, width: 3) == "ab cd ")
        precondition(transformed("ab\tx\t", .tabsToSpaces, selection: NSRange(location: 2, length: 1)) == "ab  x\t")
        precondition(transformed("😀\tx\r\n中\ty", .tabsToSpaces) == "😀   x\r\n中   y")
        precondition(transformed("    x   y   ", .spacesToTabs) == "\tx\ty\t")
        precondition(transformed("  \t    x    y", .leadingSpacesToTabs) == "  \t\tx    y")
        precondition(transformed("ab      z", .spacesToTabs, selection: NSRange(location: 3, length: 4)) == "ab \t    z")
        let roundTrip = "\ta\tbb\t\r\n\t\tx\t"
        let spaces = transformed(roundTrip, .tabsToSpaces)
        precondition(transformed(spaces, .spacesToTabs) == roundTrip)
        let expanded = BlankOperations.edit("\t😀\t", selection: NSRange(location: 1, length: 2), operation: .trimBoth, tabWidth: 4)!
        precondition(expanded.selection == NSRange(location: 0, length: 2))
        precondition(transformed("\nfirst\r\n\r\n \t\nlast\n", .removeEmptyLines, selection: NSRange(location: 1, length: 5)) == "first\r\n \t\nlast\n")
        precondition(transformed("\nfirst\r\n\r\n \t\nlast\n", .removeBlankLines) == "first\r\nlast\n")
        precondition(transformed("\r\n \t\r\n\t", .removeBlankLines).isEmpty)
        precondition(transformed("\u{00a0}\n\u{3000}\n", .removeBlankLines) == "\u{00a0}\n\u{3000}\n")
        precondition(transformed("", .tabsToSpaces).isEmpty)
        precondition(BlankOperations.edit("x", selection: NSRange(location: NSNotFound, length: 0), operation: .trimBoth, tabWidth: 4) == nil)
        let large = String(repeating: "\tx\t\r\n", count: 10_000)
        precondition(transformed(large, .tabsToSpaces) == String(repeating: "    x   \r\n", count: 10_000))
        print("Whitespace trimming, tab stops, selection, Unicode, mixed endings and empty-line removal passed")
    }
}
