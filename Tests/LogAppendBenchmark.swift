import Foundation
@main struct LogAppendBenchmark {
    static func main() throws {
        let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var baseline = Data(repeating: 65, count: 8 * 1024 * 1024)
        try baseline.write(to: url)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        _ = try file.seekToEnd()
        var times = [Double]()
        var previous: FileStamp?
        for i in 1...30 {
            let line = "日志 \(i)\r\n"
            try file.write(contentsOf: Data(line.utf8))
            let start = ProcessInfo.processInfo.systemUptime
            let change = LogMonitor.read(url, target: url, stamp: previous, bytes: baseline, format: .utf8)
            times.append(1000 * (ProcessInfo.processInfo.systemUptime - start))
            guard case .content(let stamp, let data, let extra, true, _) = change, extra == line else { fatalError() }
            previous = stamp
            baseline = data
        }
        precondition((try? Data(contentsOf: url)) == baseline)
        times.sort()
        print("8 MiB, 30 UTF-8 appends median/max ms", (times[14] + times[15]) / 2, times.last!)
    }
}
