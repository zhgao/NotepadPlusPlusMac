import Foundation
@main struct Tests {
    static func check(_ value: Bool) { precondition(value) }
    static func main() throws {
        func numbers(_ settings: ColumnEditor.Numbers, _ count: Int) throws -> [String] { try ColumnEditor.values(.numbers(settings), count: count) }
        check(try numbers(.init(initial: 8, step: 1, repeatCount: 2, leading: .zeros), 6) == ["08", "08", "09", "09", "10", "10"])
        check(try numbers(.init(initial: 1, step: 11, radix: .hexadecimal), 4) == ["1", "C", "17", "22"])
        check(try numbers(.init(initial: 15, step: 1, radix: .hexadecimal, uppercaseHex: false), 3) == ["f", "10", "11"])
        check(try numbers(.init(initial: 7, radix: .octal), 3) == ["7", "10", "11"])
        check(try numbers(.init(initial: 1, radix: .binary), 3) == ["1", "10", "11"])
        check(try numbers(.init(initial: -2, step: -1, leading: .zeros), 10).first == "-02")
        check(try numbers(.init(initial: 9, leading: .spaces), 3) == [" 9", "10", "11"])
        check(try numbers(.init(initial: 5, step: 0, repeatCount: 0), 3) == ["5", "5", "5"])
        check(try numbers(.init(initial: .max), 1) == [String(Int64.max)])
        check(try numbers(.init(initial: .max, repeatCount: 2), 2) == [String(Int64.max), String(Int64.max)])
        do { _ = try numbers(.init(initial: .max), 2); preconditionFailure() } catch ColumnEditor.Failure.overflow {}
        do { _ = try numbers(.init(initial: .min, step: -1), 2); preconditionFailure() } catch ColumnEditor.Failure.overflow {}
        check(try ColumnEditor.parse(" B ", radix: .hexadecimal, field: "step", empty: 0) == 11)
        check(try ColumnEditor.parse("", radix: .decimal, field: "repeat", empty: 1) == 1)
        do { _ = try ColumnEditor.parse("2", radix: .binary, field: "step", empty: 0); preconditionFailure() } catch ColumnEditor.Failure.invalid {}
        do { _ = try ColumnEditor.values(.text("x\ny"), count: 2); preconditionFailure() } catch ColumnEditor.Failure.invalid {}
        func apply(_ string: String, selections: [MultiSelection.Selection], config: ColumnEditor.Configuration, limit: Int = 32_000_000) throws -> (String, ColumnEditor.Prepared) {
            let prepared = try ColumnEditor.prepare(string, selections: selections, configuration: config, tabWidth: 4, maxInsertedUnits: limit)
            return ((string as NSString).replacingCharacters(in: prepared.plan.range, with: prepared.plan.replacement), prepared)
        }
        let source = "ab\r\nx\r\n\tq"
        let implicit = try apply(source, selections: [.init(NSRange(location: 2, length: 0))], config: .numbers(.init(initial: 1)))
        precondition(implicit.0 == "ab1\r\nx 2\r\n3\tq" && implicit.1.count == 3 && implicit.1.implicit)
        precondition(implicit.1.plan.selections == [.init(NSRange(location: 3, length: 0))])
        let explicit = try apply("id=id", selections: [.init(NSRange(location: 3, length: 2)), .init(NSRange(location: 0, length: 2))], config: .numbers(.init(initial: 10)))
        precondition(explicit.0 == "10=11" && explicit.1.plan.selections.map(\.range) == [NSRange(location: 0, length: 2), NSRange(location: 3, length: 2)] && !explicit.1.implicit)
        let column = MultiSelection.rectangle("ab\ncd", firstLine: 0, lastLine: 0, columns: 1..<2, tabWidth: 4)
        check(try apply("ab\ncd", selections: column, config: .text("😀")).0 == "a😀\ncd")
        let virtual = MultiSelection.rectangle("a\nb", firstLine: 0, lastLine: 1, columns: 4..<4, tabWidth: 4)
        check(try apply("a\nb", selections: virtual, config: .text("!")).0 == "a   !\nb   !")
        let scalarColumns = try apply("e\u{301}x\naaaa", selections: [.init(NSRange(location: 2, length: 0))], config: .text("!"))
        precondition(scalarColumns.0 == "e\u{301}!x\naa!aa")
        let crlf = try apply("ab\r\ncd", selections: [.init(NSRange(location: 3, length: 0))], config: .text("!"))
        precondition(crlf.0 == "ab!\r\ncd!")
        let sample = try apply("a", selections: [.init(NSRange(location: 0, length: 0))], config: .text(String(repeating: "z", count: 100)))
        precondition(sample.1.sample[0].count == 81 && sample.1.sample[0].hasSuffix("…"))
        let large = try apply(String(repeating: "x\n", count: 2001), selections: [.init(NSRange(location: 0, length: 0))], config: .numbers(.init()))
        precondition(large.1.count == 2002 && large.1.plan.selections.count == 1 && large.0.hasSuffix("2002"))
        do { _ = try apply("ab\nx", selections: [.init(NSRange(location: 2, length: 0))], config: .text("XX"), limit: 4); preconditionFailure() } catch ColumnEditor.Failure.tooLarge {}
        let cancelled = SearchCancellation(); cancelled.cancel()
        do { _ = try ColumnEditor.prepare("a", selections: [.init(NSRange(location: 0, length: 0))], configuration: .text("x"), tabWidth: 4, cancellation: cancelled); preconditionFailure() } catch ColumnEditor.Failure.cancelled {}
        print("Four bases, repeated/signed numbering, padding, overflow, implicit EOF scope, ordered replacement, virtual/tab columns, large scope and cancellation passed")
    }
}
