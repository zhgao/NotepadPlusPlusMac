import Foundation

struct FileNameFilter {
    private let expressions: [NSRegularExpression]
    init(_ specification: String) throws {
        let patterns = specification.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        expressions = try (patterns.isEmpty ? ["*"] : patterns).map { original in
            // Windows-style *.* means all names, including names without a dot.
            let pattern = original == "*.*" ? "*" : original
            var regex = "\\A", previousStar = false
            for char in pattern {
                if char == "*" { if !previousStar { regex += ".*" }; previousStar = true }
                else if char == "?" { regex += "."; previousStar = false }
                else { regex += NSRegularExpression.escapedPattern(for: String(char)); previousStar = false }
            }
            return try NSRegularExpression(pattern: regex + "\\z", options: [.caseInsensitive, .dotMatchesLineSeparators])
        }
    }
    func matches(_ name: String) -> Bool {
        let range = NSRange(location: 0, length: (name as NSString).length)
        return expressions.contains { $0.firstMatch(in: name, range: range) != nil }
    }
}
