import Foundation
@main struct Tests {
    static func main() {
        let text = "SELECT custom_column custom_count\ncus"
        let range = NSRange(location: (text as NSString).length - 3, length: 3)
        let matches = WordCompletion.candidates(in: text, partialRange: range, language: .sql)
        precondition(matches == ["custom_column", "custom_count"])
        precondition(WordCompletion.candidates(in: "sel", partialRange: NSRange(location: 0, length: 3), language: .sql).contains("SELECT"))
        precondition(WordCompletion.candidates(in: "中文词汇 中", partialRange: NSRange(location: 5, length: 1), language: .plain) == ["中文词汇"])
        precondition(WordCompletion.candidates(in: "", partialRange: NSRange(location: 0, length: 0), language: .sql).isEmpty)
        print("Keyword and document word completion tests passed")
    }
}
