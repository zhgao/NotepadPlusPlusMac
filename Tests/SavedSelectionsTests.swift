import Foundation

@main struct SavedSelectionsTests {
    static func main() throws {
        let text = "A🙂\r\n\t中\ne\u{301}x" as NSString
        let rectangle = MultiSelection.rectangle(text as String, firstLine: 0, lastLine: 2, columns: 2..<3, tabWidth: 4)
        let primary = NSRange(location: rectangle[0].range.location, length: 0)
        let saved = SavedSelections(rectangle)!
        let decoded = try JSONDecoder().decode(SavedSelections.self, from: JSONEncoder().encode(saved))
        precondition(decoded.restore(in: text, primary: primary) == rectangle)
        precondition(decoded.restore(in: text, primary: NSRange(location: 0, length: 0)) == nil)
        let valid = MultiSelection.Selection(NSRange(location: 0, length: 0))
        for offset in [-1, 2, 4, 9, 100, Int.max] {
            let invalid = MultiSelection.Selection(NSRange(location: offset, length: 0))
            precondition(SavedSelections([valid, invalid])!.restore(in: text, primary: valid.range) == nil)
        }
        let data = try JSONEncoder().encode(RecoveryDocument(originalPath: nil, text: text as String, cursor: 0))
        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let malformed: [Any] = ["invalid", [1], [],
            [["location": 0, "length": Int.max, "prefix": 0, "suffix": 0]],
            [["location": 0, "length": 0, "prefix": 0, "suffix": 0, "left": 9, "right": 1]],
            [["location": 0, "length": 0, "prefix": Int.max, "suffix": 0]],
            [["location": 0, "length": 0, "prefix": 0, "suffix": 0, "anchor": 0, "head": 7]]]
        for item in malformed {
            object["selections"] = item
            let restored = try JSONDecoder().decode(RecoveryDocument.self, from: JSONSerialization.data(withJSONObject: object))
            precondition(restored.text == text as String && restored.cursor == 0)
            precondition(restored.selections?.restore(in: text, primary: valid.range) == nil)
        }
        let limit = (0..<1000).map { MultiSelection.Selection(NSRange(location: $0, length: 0)) }
        precondition(SavedSelections(limit)?.restore(in: String(repeating: "x", count: 999) as NSString, primary: valid.range) == limit)
        precondition(SavedSelections(limit + [valid]) == nil)
    }
}
