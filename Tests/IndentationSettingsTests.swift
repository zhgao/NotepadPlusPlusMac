import Foundation

@main struct Tests {
    static func main() {
        let suite = "notemac.indentation-test.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Defaults unavailable") }
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(IndentationSettings.load(from: defaults) == IndentationSettings())
        let settings = IndentationSettings(width: 3, useSpaces: true); settings.save(to: defaults)
        precondition(IndentationSettings.load(from: defaults) == settings)
        precondition(IndentationSettings(width: 0).width == 1 && IndentationSettings(width: 200).width == 16)
        precondition(settings.spacesToNextStop(in: "a\tb" as NSString, at: 3) == 2)
        precondition(settings.spacesToNextStop(in: "中文" as NSString, at: 2) == 1)
        print("Indentation settings tests passed")
    }
}
