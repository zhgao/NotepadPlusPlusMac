import Foundation
@main struct Tests {
    static func main() {
        precondition(CaseConversion.Mode.allCases.count == 8)
        precondition(CaseConversion.convert("StArT mIxEd", mode: .uppercase) == "START MIXED")
        precondition(CaseConversion.convert("StArT mIxEd", mode: .lowercase) == "start mixed")
        precondition(CaseConversion.convert("isCharAlpha NMumericW", mode: .proper) == "Ischaralpha Nmumericw")
        precondition(CaseConversion.convert("isCharAlpha NMumericW", mode: .properBlend) == "IsCharAlpha NMumericW")
        precondition(CaseConversion.convert("tHis Is A Sentence. iS tHis Second?", mode: .sentence) == "This is a sentence. Is this second?")
        precondition(CaseConversion.convert("tHis Is A Sentence. iS tHis Second?", mode: .sentenceBlend) == "THis Is A Sentence. IS tHis Second?")
        precondition(CaseConversion.convert("StArT mIxEd", mode: .invert) == "sTaRt MiXeD")
        precondition(CaseConversion.convert("DON'T O’NEILL foo_bar 2HELLO", mode: .proper) == "Don't O’neill Foo_Bar 2hello")
        precondition(CaseConversion.convert("hello.world?yes! OK. \"NEXT\"", mode: .sentence) == "Hello.world?yes! Ok. \"Next\"")
        precondition(CaseConversion.convert("a i am (i'm) here", mode: .sentence) == "A I am (I'm) here")
        for eol in ["\n", "\r\n", "\r"] {
            precondition(CaseConversion.convert("ONE" + eol + "TWO" + eol + eol + "THREE", mode: .sentence) == "One" + eol + "two" + eol + eol + "Three")
        }
        precondition(CaseConversion.convert("straße İ中文😀e\u{301}", mode: .uppercase) == "STRASSE İ中文😀E\u{301}")
        precondition(CaseConversion.convert("ΟΣ İ", mode: .lowercase) == "οσ i\u{307}")
        precondition(CaseConversion.convert("𐐨𐐀", mode: .invert) == "𐐀𐐨")
        var high = true
        precondition(CaseConversion.convert("ab CD 12!", mode: .random, randomUppercase: { defer { high.toggle() }; return high }) == "Ab Cd 12!")
        let source = "ß x İ tail"
        var reverse = MultiSelection.Selection(NSRange(location: 0, length: 1)); reverse.anchor = 1; reverse.head = 0
        let selections = [reverse, MultiSelection.Selection(NSRange(location: 4, length: 1)), .init(NSRange(location: 10, length: 0))]
        let plan = MultiSelection.changingCase(source, selections: selections, mode: .uppercase)!
        precondition((source as NSString).replacingCharacters(in: plan.range, with: plan.replacement) == "SS x İ tail")
        precondition(plan.selections.map(\.range) == [NSRange(location: 0, length: 2), NSRange(location: 5, length: 1), NSRange(location: 11, length: 0)])
        precondition(plan.selections[0].anchor == 2 && plan.selections[0].head == 0)
        let tabs = "\tstraße\r\n\tmiXeD"
        let columns = MultiSelection.rectangle(tabs, firstLine: 0, lastLine: 1, columns: 2..<10, tabWidth: 4)
        let rectangle = MultiSelection.changingCase(tabs, selections: columns, mode: .uppercase)!
        let changed = (tabs as NSString).replacingCharacters(in: rectangle.range, with: rectangle.replacement)
        precondition(changed == "\tSTRASSE\r\n\tMIXED", "Case conversion changed whitespace")
        precondition(rectangle.selections[0].columns == 2..<11 && rectangle.selections[1].columns == 2..<10)
        precondition(rectangle.selections.allSatisfy { $0.prefix == 2 })
        let emptyColumn = MultiSelection.rectangle("\ta\n\tb", firstLine: 0, lastLine: 1, columns: 2..<2, tabWidth: 4)
        precondition(MultiSelection.changingCase("\ta\n\tb", selections: emptyColumn, mode: .uppercase)!.changes.isEmpty)
        let unchanged = MultiSelection.changingCase("123\t中文", selections: [.init(NSRange(location: 0, length: 6))], mode: .proper)!
        precondition(unchanged.changes.isEmpty)
        let dense = String(repeating: "ß ", count: 1000)
        let denseSelections = (0..<1000).map { MultiSelection.Selection(NSRange(location: $0 * 2, length: 1)) }
        let densePlan = MultiSelection.changingCase(dense, selections: denseSelections, mode: .uppercase)!
        precondition((dense as NSString).replacingCharacters(in: densePlan.range, with: densePlan.replacement) == String(repeating: "SS ", count: 1000))
        precondition(densePlan.selections.last!.range == NSRange(location: 2997, length: 2))
        print("Eight modes, contractions, sentence boundaries, CRLF, Unicode expansion, selected ranges, tab preservation and 1000 selections passed")
    }
}
