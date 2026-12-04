import Foundation
@main struct Tests {
    static func main() {
        let mixed = "中文\r\nsecond\nthird\rfourth"
        precondition(LineEnding.description(mixed) == "混合换行")
        for ending in LineEnding.allCases {
            let converted = LineEnding.convert(mixed, to: ending)
            precondition(converted == ["中文", "second", "third", "fourth"].joined(separator: ending.separator))
            precondition(LineEnding.description(converted) == ending.rawValue)
            precondition(LineEnding.convert(converted, to: ending) == converted)
        }
        print("Line ending conversion tests passed")
    }
}
