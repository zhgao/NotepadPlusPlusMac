import Foundation

@main struct Tests {
    static func main() {
        func apply(_ text: String, _ edit: LineOperations.Edit?) -> (String, NSRange) {
            guard let edit else { fatalError("Missing edit") }
            let result = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            precondition(NSMaxRange(edit.selection) <= (result as NSString).length)
            return (result, edit.selection)
        }
        let whitespace = "  中 \t\r\n\t x \nend\t\r  "
        let trim = apply(whitespace, LineOperations.trimTrailingWhitespace(whitespace, selection: NSRange(location: 0, length: (whitespace as NSString).length)))
        precondition(trim.0 == "  中\r\n\t x\nend\r")
        precondition(trim.1.length == (trim.0 as NSString).length)
        let caretTrim = apply("a  \nb", LineOperations.trimTrailingWhitespace("a  \nb", selection: NSRange(location: 2, length: 0)))
        precondition(caretTrim.0 == "a\nb" && caretTrim.1.location == 1)
        precondition(LineOperations.trimTrailingWhitespace("a\r\nb", selection: NSRange(location: 0, length: 0)) == nil)
        let upper = apply("straße", LineOperations.changeCase("straße", selection: NSRange(location: 0, length: 6), uppercase: true))
        precondition(upper.0 == "STRASSE" && upper.1.length == 7)
        let lower = apply("ABC中文😀", LineOperations.changeCase("ABC中文😀", selection: NSRange(location: 0, length: 7), uppercase: false))
        precondition(lower.0 == "abc中文😀")
        precondition(LineOperations.changeCase("x", selection: NSRange(location: 0, length: 0), uppercase: true) == nil)
        let text = "一\r\ntwo\r\nthree"
        let a = apply(text, LineOperations.duplicate(text, selection: NSRange(location: 3, length: 0)))
        precondition(a.0 == "一\r\ntwo\r\ntwo\r\nthree" && a.1.location == 8)
        let b = apply(text, LineOperations.duplicate(text, selection: NSRange(location: 8, length: 0)))
        precondition(b.0 == "一\r\ntwo\r\nthree\r\nthree" && b.1.location == 15)
        let c = apply(text, LineOperations.delete(text, selection: NSRange(location: 8, length: 0)))
        precondition(c.0 == "一\r\ntwo" && c.1.location == 6)
        let d = apply("a\nb\nc\n", LineOperations.delete("a\nb\nc\n", selection: NSRange(location: 0, length: 4)))
        precondition(d.0 == "c\n")
        let e = apply("a\n", LineOperations.duplicate("a\n", selection: NSRange(location: 2, length: 0)))
        precondition(e.0 == "a\n\n" && e.1.location == 3)
        let f = apply("a\n", LineOperations.delete("a\n", selection: NSRange(location: 2, length: 0)))
        precondition(f.0 == "a")
        precondition(LineOperations.duplicate("", selection: NSRange(location: 0, length: 0)) == nil)
        precondition(LineOperations.delete("a", selection: NSRange(location: 3, length: 0)) == nil)
        let joined = apply("head\n一\r\ntwo\rthree\nend", LineOperations.join("head\n一\r\ntwo\rthree\nend", selection: NSRange(location: 6, length: 9)))
        precondition(joined.0 == "head\n一 two three\nend")
        let boundary = apply("a\nb\nc\n", LineOperations.join("a\nb\nc\n", selection: NSRange(location: 0, length: 4)))
        precondition(boundary.0 == "a b\nc\n")
        precondition(LineOperations.join("a\nb", selection: NSRange(location: 0, length: 0)) == nil)
        precondition(LineOperations.join("a\nb", selection: NSRange(location: 0, length: 1)) == nil)
        let multi = "一\r\n  二\r\n\t三", startThird = (multi as NSString).range(of: "\t三").location
        let selected = NSRange(location: 0, length: startThird)
        let indented = apply(multi, LineOperations.indent(multi, selection: selected, remove: false))
        precondition(indented.0 == "\t一\r\n\t  二\r\n\t三" && indented.1 == NSRange(location: 0, length: startThird + 2))
        let undone = apply(indented.0, LineOperations.indent(indented.0, selection: indented.1, remove: true))
        precondition(undone.0 == multi && undone.1 == selected)
        let spaces = "    中文\n\tfoo\n  bar"
        let unindented = apply(spaces, LineOperations.indent(spaces, selection: NSRange(location: 0, length: (spaces as NSString).length), remove: true))
        precondition(unindented.0 == "中文\nfoo\nbar")
        let empty = apply("", LineOperations.indent("", selection: NSRange(location: 0, length: 0), remove: false))
        precondition(empty.0 == "\t" && empty.1.location == 1)
        precondition(LineOperations.indent("abc", selection: NSRange(location: 0, length: 0), remove: true) == nil)
        let twoSpaces = apply("one\ntwo", LineOperations.indent("one\ntwo", selection: NSRange(location: 0, length: 7), remove: false, spacesPerTab: 2, useSpaces: true))
        precondition(twoSpaces.0 == "  one\n  two")
        let removeTwo = apply(twoSpaces.0, LineOperations.indent(twoSpaces.0, selection: twoSpaces.1, remove: true, spacesPerTab: 2, useSpaces: true))
        precondition(removeTwo.0 == "one\ntwo")
        for sample in ["a\nb\n", "a\r\nb\r\nc", "\t中\r b"] {
            let length = (sample as NSString).length
            for start in 0...length { for end in start...length {
                let first = apply(sample, LineOperations.indent(sample, selection: NSRange(location: start, length: end - start), remove: false))
                let restored = apply(first.0, LineOperations.indent(first.0, selection: first.1, remove: true))
                precondition(restored.0 == sample, "Indent round trip failed at \(start)..\(end) in \(sample.debugDescription)")
            } }
        }
        let moveUp = apply("一\r\ntwo\nthree", LineOperations.move("一\r\ntwo\nthree", selection: NSRange(location: 3, length: 0), up: true))
        precondition(moveUp.0 == "two\n一\r\nthree" && moveUp.1.location == 0)
        let moveDown = apply("a\r\nb", LineOperations.move("a\r\nb", selection: NSRange(location: 0, length: 0), up: false))
        precondition(moveDown.0 == "b\r\na" && moveDown.1.location == 3)
        let multiMove = apply("top\n中\n文\nbottom", LineOperations.move("top\n中\n文\nbottom", selection: NSRange(location: 4, length: 4), up: true))
        precondition(multiMove.0 == "中\n文\ntop\nbottom" && multiMove.1 == NSRange(location: 0, length: 4))
        let endBlank = apply("a\n", LineOperations.move("a\n", selection: NSRange(location: 0, length: 0), up: false))
        precondition(endBlank.0 == "\na" && endBlank.1.location == 1)
        precondition(LineOperations.move("a\nb", selection: NSRange(location: 0, length: 0), up: true) == nil)
        precondition(LineOperations.move("a\nb", selection: NSRange(location: 2, length: 0), up: false) == nil)
        for sample in ["a\nb\nc", "a\r\nb\r\nc", "一\rB\nC", "a\n"] {
            let length = (sample as NSString).length
            for start in 0...length { for end in start...length {
                if let down = LineOperations.move(sample, selection: NSRange(location: start, length: end - start), up: false) {
                    let changed = apply(sample, down)
                    guard let up = LineOperations.move(changed.0, selection: changed.1, up: true) else { fatalError("Cannot reverse move") }
                    precondition(apply(changed.0, up).0 == sample, "Move round trip failed at \(start)..\(end) in \(sample.debugDescription)")
                }
            } }
        }
        print("Line operations tests passed")
    }
}
