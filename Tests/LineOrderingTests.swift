import Foundation
@main struct Tests {
    static func transformed(_ text: String, _ operation: LineOrdering.Operation, selection: NSRange? = nil) -> String {
        guard let edit = try! LineOrdering.edit(text, selection: selection ?? NSRange(location: 0, length: 0), operation: operation, locale: Locale(identifier: "en_US")) else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }
    static func main() throws {
        precondition(transformed("b\r\na\r\nc", .sort(.lexical, descending: false)) == "a\r\nb\r\nc")
        precondition(transformed("b\ra\rc\r", .sort(.lexical, descending: true)) == "c\rb\ra\r")
        precondition(transformed("Z\na\nA\nz", .sort(.caseInsensitive, descending: false)) == "a\nA\nZ\nz")
        precondition(transformed("Z\na\nA\nz", .sort(.caseInsensitive, descending: true)) == "Z\nz\na\nA")
        precondition(transformed("file10\nfile2\nfile1", .sort(.integer, descending: false)) == "file1\nfile2\nfile10")
        precondition(transformed("192.168.0.1\n8.8.8.8\n192.168.0.2", .sort(.integer, descending: false)) == "8.8.8.8\n192.168.0.1\n192.168.0.2")
        precondition(transformed("-2\n-10\n0\n-1\n2", .sort(.integer, descending: false)) == "-10\n-2\n-1\n0\n2")
        precondition(transformed("2\n02\n002\n10", .sort(.integer, descending: false)) == "002\n02\n2\n10")
        let huge = String(repeating: "9", count: 200)
        precondition(transformed(huge + "\n10\n" + huge + "0", .sort(.integer, descending: false)) == "10\n" + huge + "\n" + huge + "0")
        precondition(transformed("9.876\n10.234\n-0.5\n  \n", .sort(.decimalDot, descending: false)) == "  \n-0.5\n9.876\n10.234\n")
        precondition(transformed("9,876\n10,234\n-0,5", .sort(.decimalComma, descending: true)) == "10,234\n9,876\n-0,5")
        precondition(transformed("2 first\n2 second\n1 third", .sort(.decimalDot, descending: false)) == "1 third\n2 first\n2 second")
        do {
            _ = try LineOrdering.edit("valid outside\n2\n-\n1", selection: NSRange(location: 14, length: 5), operation: .sort(.decimalDot, descending: false))
            preconditionFailure("Invalid numeric row was accepted")
        } catch let error as LineOrdering.InvalidNumber { precondition(error.line == 3) }
        precondition(transformed("aaa\nx\nyy\nz", .sort(.length, descending: false)) == "x\nz\nyy\naaa")
        precondition(transformed("file10\nfile2", .sort(.locale, descending: false)) == "file2\nfile10")
        let selected = "outside\nc\nb\na\nafter"
        let edit = try LineOrdering.edit(selected, selection: NSRange(location: 9, length: 3), operation: .sort(.lexical, descending: false))!
        precondition((selected as NSString).replacingCharacters(in: edit.range, with: edit.replacement) == "outside\nb\nc\na\nafter")
        precondition(edit.selection == NSRange(location: 8, length: 4))
        precondition(transformed("b\r\na\rc", .sort(.lexical, descending: false)) == "a\r\nb\rc")
        precondition(transformed("a\nb\n", .reverse) == "b\na\n")
        precondition(transformed("a\na\nb\na\nA\n", .removeDuplicates) == "a\nb\nA\n")
        precondition(transformed("a\na\nb\na\nA", .removeConsecutiveDuplicates) == "a\nb\na\nA")
        precondition(transformed("a\n\n\nb\n\n", .removeDuplicates) == "a\n\nb\n")
        let unicode = "e\u{301}\né\n中文\n😀"
        precondition(transformed(unicode, .removeDuplicates) == unicode)
        let random = transformed("a\nb\na\nc", .randomize)
        precondition(random.split(separator: "\n").sorted() == ["a", "a", "b", "c"])
        let invalid = try LineOrdering.edit("one", selection: NSRange(location: NSNotFound, length: 0), operation: .reverse)
        precondition(invalid == nil)
        precondition(transformed("", .reverse).isEmpty)
        let count = 10_000
        let large = (0..<count).reversed().map { "\($0).25" }.joined(separator: "\n")
        let started = Date()
        let sorted = transformed(large, .sort(.decimalDot, descending: false))
        precondition(sorted == (0..<count).map { "\($0).25" }.joined(separator: "\n"))
        print("10,000 decimal rows sorted in \(Date().timeIntervalSince(started)) seconds")
        print("All sorting modes, large integers, selection boundaries, separators, reversal and duplicate removal passed")
    }
}
