import Foundation

struct IndentationSettings: Equatable {
    let width: Int
    let useSpaces: Bool
    init(width: Int = 4, useSpaces: Bool = false) { self.width = min(16, max(1, width)); self.useSpaces = useSpaces }
    static func load(from defaults: UserDefaults) -> IndentationSettings {
        let raw = defaults.object(forKey: "indentWidth") as? Int ?? 4
        return IndentationSettings(width: raw, useSpaces: defaults.bool(forKey: "indentUseSpaces"))
    }
    func save(to defaults: UserDefaults) { defaults.set(width, forKey: "indentWidth"); defaults.set(useSpaces, forKey: "indentUseSpaces") }
    static func languageOverride(_ language: String, from defaults: UserDefaults) -> IndentationSettings? {
        guard let values = defaults.dictionary(forKey: "indentLanguage." + language),
              let width = values["width"] as? Int, let spaces = values["useSpaces"] as? Bool else { return nil }
        return IndentationSettings(width: width, useSpaces: spaces)
    }
    static func setLanguageOverride(_ settings: IndentationSettings?, language: String, defaults: UserDefaults) {
        let key = "indentLanguage." + language
        if let settings { defaults.set(["width": settings.width, "useSpaces": settings.useSpaces], forKey: key) }
        else { defaults.removeObject(forKey: key) }
    }
    func spacesToNextStop(in text: NSString, at position: Int) -> Int {
        let safe = min(max(0, position), text.length)
        let start = text.lineRange(for: NSRange(location: safe, length: 0)).location
        let prefix = text.substring(with: NSRange(location: start, length: safe - start))
        var column = 0
        for character in prefix { if character == "\t" { column += width - column % width } else { column += 1 } }
        return width - column % width
    }
}
