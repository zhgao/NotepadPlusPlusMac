import Foundation

struct FileNameFilter {
    private var included: [NSRegularExpression] = []
    private var excluded: [NSRegularExpression] = []
    init(_ specification: String) throws {
        let patterns = specification.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for rule in patterns {
            let excludes = rule.hasPrefix("!") && rule.count > 1
            let original = excludes ? String(rule.dropFirst()) : rule
            // Windows-style *.* means all names, including names without a dot.
            let pattern = original == "*.*" ? "*" : original
            var regex = "\\A", previousStar = false
            for char in pattern {
                if char == "*" { if !previousStar { regex += ".*" }; previousStar = true }
                else if char == "?" { regex += "."; previousStar = false }
                else { regex += NSRegularExpression.escapedPattern(for: String(char)); previousStar = false }
            }
            let expression = try NSRegularExpression(pattern: regex + "\\z", options: [.caseInsensitive, .dotMatchesLineSeparators])
            if excludes { excluded.append(expression) } else { included.append(expression) }
        }
    }
    func matches(_ name: String) -> Bool {
        let range = NSRange(location: 0, length: (name as NSString).length)
        func matchesName(_ expression: NSRegularExpression) -> Bool {
            expression.firstMatch(in: name, range: range) != nil
        }
        return (included.isEmpty || included.contains(where: matchesName)) && !excluded.contains(where: matchesName)
    }
}
