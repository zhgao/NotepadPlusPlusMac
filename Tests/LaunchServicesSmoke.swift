import AppKit

// Run with "swift Tests/LaunchServicesSmoke.swift /path/to/Notepad++Mac.app".
// Exercise macOS open events with isolated preferences, session and bundle ID.
func smoke() throws {
    let fm = FileManager.default
    let id = "local.notemac.smoke." + UUID().uuidString
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    let bundle = root.appendingPathComponent("IsolatedEditor.app")
    let workspace = NSWorkspace.shared
    var launched: NSRunningApplication?
    defer {
        if let app = launched, !app.isTerminated { app.terminate() }
        UserDefaults.standard.removePersistentDomain(forName: id)
        if launched?.isTerminated != false { try? fm.removeItem(at: root) }
    }
    func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: id, code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    func run(_ executable: String, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        try check(process.terminationStatus == 0, executable)
    }
    func wait(_ message: String, until condition: () -> Bool) throws {
        let limit = Date().addingTimeInterval(20)
        while !condition() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        try check(condition(), message)
    }
    func openFiles(_ urls: [URL], new: Bool) throws -> NSRunningApplication {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = new
        config.environment = ["CFFIXED_USER_HOME": root.path, "HOME": root.path]
        config.arguments = ["-keepDraftsOnQuit", "YES", "-ApplePersistenceIgnoreState", "YES"]
        var result: Result<NSRunningApplication, Error>?
        workspace.open(urls, withApplicationAt: bundle, configuration: config) { app, error in
            if let app { result = .success(app) }
            else if let error { result = .failure(error) }
        }
        try wait("open event timed out") { result != nil }
        let app = try result!.get()
        try check(app.bundleIdentifier == id, "unexpected process")
        return app
    }
    try check(CommandLine.arguments.count == 2, "expected app path")
    let installed = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
    try fm.copyItem(at: installed, to: bundle)
    try run("/usr/bin/plutil", ["-replace", "CFBundleIdentifier", "-string", id, bundle.appendingPathComponent("Contents/Info.plist").path])
    try run("/usr/bin/codesign", ["--force", "--sign", "-", bundle.path])
    let folder = root.appendingPathComponent("工作区", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    let files = ["中文 🙂.sql", "a.json", "b.xml", "c.yaml", "d.ini"].map { folder.appendingPathComponent($0) }
    for (index, url) in files.enumerated() {
        try Data((index == 0 ? String(repeating: "SELECT '中文';\n", count: 20000) : "test").utf8).write(to: url)
    }
    let first = try openFiles([files[0], files[1]], new: true)
    launched = first
    let directory = root.appendingPathComponent("Library/Application Support/NotepadPlusPlusMac")
    try wait("isolated session lock") { fm.fileExists(atPath: directory.appendingPathComponent("session.lock").path) }
    try wait("cold start") { first.isFinishedLaunching }
    for url in files + [folder] {
        let handlers = workspace.urlsForApplications(toOpen: url)
        try check(handlers.contains { $0.resolvingSymlinksInPath().path == installed.path },
                  "missing Open With registration for " + url.lastPathComponent)
    }
    let second = try openFiles([folder, files[2], files[3], files[4], files[0]], new: false)
    try check(first.processIdentifier == second.processIdentifier, "warm open started another instance")
    let preferences = UserDefaults.standard
    try wait("workspace and last file") {
        let domain = preferences.persistentDomain(forName: id)
        let roots = domain?["workspaceFolders"] as? [String]
        let recent = domain?["recentFilePaths"] as? [String]
        return roots?.first == folder.path && recent?.count == files.count && recent?.first == files[0].path
    }
    try check(first.terminate(), "could not request normal exit")
    try wait("application exit") { first.isTerminated }
    let data = try Data(contentsOf: directory.appendingPathComponent("session.json"))
    let session = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let items = session["items"] as! [[String: Any]]
    func canonical(_ path: String) -> URL { URL(fileURLWithPath: path).resolvingSymlinksInPath() }
    try check(items.count == files.count && items.compactMap { $0["path"] as? String }.map(canonical) == files.map { $0.resolvingSymlinksInPath() }, "order or duplicate tab: \(items.map { ($0["path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "?" })")
    try check((session["selectedPath"] as? String).map(canonical) == files[0].resolvingSymlinksInPath(), "selected tab")
    try check(items.first?["language"] as? String == "SQL", "SQL detection")
    print("Launch Services passed, cold and warm events, workspace, duplicate reuse, order and SQL")
}
do { try smoke() } catch { print(error.localizedDescription); exit(1) }
