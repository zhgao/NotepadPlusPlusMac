import Foundation

struct FileNameFilter {
    private var included: [NSRegularExpression] = []
    private var excluded: [NSRegularExpression] = []
    private var rootFolders: [NSRegularExpression] = []
    private var recursiveFolders: [NSRegularExpression] = []
    init(_ specification: String) throws {
        let patterns = specification.split { $0 == ";" || $0.isWhitespace }.map(String.init)
        for rule in patterns {
            let excludes = rule.hasPrefix("!") && rule.count > 1
            let recursiveFolder = rule.hasPrefix("!+\\")
            let rootFolder = rule.hasPrefix("!\\")
            let prefixLength = recursiveFolder ? 3 : rootFolder ? 2 : excludes ? 1 : 0
            let original = String(rule.dropFirst(prefixLength))
            // Windows-style *.* means all names, including names without a dot.
            let pattern = original == "*.*" ? "*" : original
            var regex = "\\A", previousStar = false
            for char in pattern {
                if char == "*" { if !previousStar { regex += ".*" }; previousStar = true }
                else if char == "?" { regex += "."; previousStar = false }
                else { regex += NSRegularExpression.escapedPattern(for: String(char)); previousStar = false }
            }
            let expression = try NSRegularExpression(pattern: regex + "\\z", options: [.caseInsensitive, .dotMatchesLineSeparators])
            if recursiveFolder { recursiveFolders.append(expression) }
            else if rootFolder { rootFolders.append(expression) }
            else if excludes { excluded.append(expression) }
            else { included.append(expression) }
        }
    }
    func excludesFolder(_ name: String, atRoot: Bool) -> Bool {
        let range = NSRange(name.startIndex..., in: name)
        func matches(_ expression: NSRegularExpression) -> Bool {
            expression.firstMatch(in: name, range: range) != nil
        }
        return recursiveFolders.contains(where: matches) || (atRoot && rootFolders.contains(where: matches))
    }
    func matches(_ name: String) -> Bool {
        let range = NSRange(location: 0, length: (name as NSString).length)
        func matchesName(_ expression: NSRegularExpression) -> Bool {
            expression.firstMatch(in: name, range: range) != nil
        }
        return (included.isEmpty || included.contains(where: matchesName)) && !excluded.contains(where: matchesName)
    }
}
