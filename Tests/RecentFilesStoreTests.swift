import Foundation
@main struct Tests {
    static func main() {
        let suite = "notemac.recents-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = RecentFilesStore(defaults: defaults)
        precondition(store.paths.isEmpty)
        for index in 0..<25 { store.note(URL(fileURLWithPath: "/tmp/test-\(index).sql")) }
        precondition(store.paths.count == 20 && store.paths.first == "/tmp/test-24.sql")
        store.note(URL(fileURLWithPath: "/tmp/test-10.sql"))
        precondition(store.paths.first == "/tmp/test-10.sql" && store.paths.count == 20)
        precondition(RecentFilesStore(defaults: defaults).paths == store.paths)
        defaults.set("preserved", forKey: "otherSetting")
        store.clear()
        precondition(store.paths.isEmpty && defaults.string(forKey: "otherSetting") == "preserved")
        print("Recent files persistence, deduplication and clear tests passed")
    }
}
