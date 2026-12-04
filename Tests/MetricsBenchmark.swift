import Foundation

@main struct Benchmark {
    static func main() {
        let text = String(repeating: "sample line\n", count: 100_000), ns = text as NSString
        let indexStart = Date(); let metrics = TextMetrics(text); let indexTime = Date().timeIntervalSince(indexStart)
        let cursorStart = Date(); var checksum = 0
        for i in 0..<1_000 { checksum += metrics.position(in: ns, offset: (i * 997) % ns.length).line }
        let cursorTime = Date().timeIntervalSince(cursorStart)
        precondition(checksum > 0)
        print(String(format: "100k lines: index %.3fs, 1000 cursor positions %.3fs", indexTime, cursorTime))
    }
}
