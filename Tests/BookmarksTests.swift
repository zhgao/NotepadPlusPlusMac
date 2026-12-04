import Foundation

@main struct Tests {
    static func main() {
        var marks = Bookmarks(); marks.toggle(1); marks.toggle(3)
        precondition(marks.next(after: 1, backwards: false) == 3 && marks.next(after: 3, backwards: false) == 1)
        precondition(marks.next(after: 1, backwards: true) == 3)
        marks.apply(old: "a\nb\nc\nd", range: NSRange(location: 0, length: 0), replacement: "new\n")
        precondition(marks.lines == [2, 4])
        marks.apply(old: "new\na\nb\nc\nd", range: NSRange(location: 0, length: 4), replacement: "")
        precondition(marks.lines == [1, 3])
        marks.apply(old: "a\nb\nc\nd", range: NSRange(location: 0, length: 6), replacement: "  a\n  b\n  c\n")
        precondition(marks.lines == [1, 3])
        print("Bookmark model tests passed")
    }
}
