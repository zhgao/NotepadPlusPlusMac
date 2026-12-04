import Foundation
import Darwin

@main struct Tests {
    static func main() throws {
        if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "hold-lock" {
            let held = try RecoverySessionLock(snapshotURL: URL(fileURLWithPath: CommandLine.arguments[2]))
            FileHandle.standardOutput.write(Data([1])); _ = FileHandle.standardInput.readData(ofLength: 1)
            withExtendedLifetime(held) {}; return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("session.json")
        let snapshot = RecoverySnapshot(version: 1, savedAt: Date(timeIntervalSince1970: 1), documents: [RecoveryDocument(originalPath: "/tmp/原文件.sql", text: "SELECT '中文';\r\n"), RecoveryDocument(originalPath: nil, text: "未保存")])
        try RecoveryStore.save(snapshot, to: file)
        let restored = try RecoveryStore.load(from: file)
        precondition(restored == snapshot)
        let oldJSON = Data("{\"version\":1,\"savedAt\":1,\"documents\":[{\"originalPath\":\"/tmp/old\",\"text\":\"旧版\"}]}".utf8)
        let old = try JSONDecoder().decode(RecoverySnapshot.self, from: oldJSON)
        precondition(old.documents[0].text == "旧版" && old.documents[0].originalBytes == nil)
        let full = RecoverySnapshot(version: 1, savedAt: Date(timeIntervalSince1970: 3), documents: [RecoveryDocument(originalPath: "/tmp/original", text: "edited", originalTargetPath: "/tmp/target", originalBytes: Data("baseline".utf8), format: "utf8", language: "SQL", cursor: 3)])
        let decodedFull = try JSONDecoder().decode(RecoverySnapshot.self, from: JSONEncoder().encode(full)); precondition(decodedFull == full)
        // Legacy files have no lock marker and must not be misidentified as crashes.
        let legacy = try RecoveryStore.abandoned(in: directory); precondition(legacy.isEmpty)
        var lock: RecoverySessionLock? = try RecoverySessionLock(snapshotURL: file)
        let active = try RecoveryStore.abandoned(in: directory); precondition(active.isEmpty)
        withExtendedLifetime(lock) {}
        lock = nil
        let abandoned = try RecoveryStore.abandoned(in: directory); precondition(abandoned.map { $0.resolvingSymlinksInPath().path } == [file.resolvingSymlinksInPath().path])
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let newer = RecoverySnapshot(version: 1, savedAt: Date(timeIntervalSince1970: 2), documents: [])
        try RecoveryStore.save(newer, to: file)
        let replaced = try RecoveryStore.load(from: file)
        precondition(replaced == newer)
        let clean = try RecoveryStore.abandoned(in: directory); precondition(clean.isEmpty)
        let crashFile = directory.appendingPathComponent("child.json")
        try RecoveryStore.save(snapshot, to: crashFile)
        let ready = Pipe(), stop = Pipe(), child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]); child.arguments = ["hold-lock", crashFile.path]
        child.standardOutput = ready; child.standardInput = stop; try child.run()
        precondition(ready.fileHandleForReading.readData(ofLength: 1) == Data([1]))
        let whileActive = try RecoveryStore.abandoned(in: directory); precondition(whileActive.isEmpty)
        stop.fileHandleForWriting.write(Data([1])); child.waitUntilExit(); precondition(child.terminationStatus == 0)
        let afterExit = try RecoveryStore.abandoned(in: directory); precondition(afterExit.count == 1 && afterExit[0].lastPathComponent == "child.json")
        print("Recovery storage tests passed")
    }
}
