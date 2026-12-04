import Foundation

@main struct Tests {
    static func main() {
        func apply(_ text: String, _ edit: LineOperations.Edit?) -> (String, NSRange) {
            guard let edit else { fatalError("Missing edit") }
            let result = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            precondition(NSMaxRange(edit.selection) <= (result as NSString).length)
            return (result, edit.selection)
        }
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
        print("Line operations tests passed")
    }
}
