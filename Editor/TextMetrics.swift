import Foundation

// UTF-16 offsets match AppKit selections. Construct on a background queue.
struct TextMetrics {
    let starts: [Int]
    let length: Int
    let lineEnding: String
    init(_ text: String) {
        let units = Array(text.utf16); length = units.count
        var offsets = [0], crlf = 0, lf = 0, cr = 0, i = 0
        while i < units.count {
            if units[i] == 13 {
                if i + 1 < units.count && units[i + 1] == 10 { crlf += 1; i += 2 } else { cr += 1; i += 1 }
                offsets.append(i)
            } else if units[i] == 10 { lf += 1; i += 1; offsets.append(i) }
            else { i += 1 }
        }
        starts = offsets
        if [crlf, lf, cr].filter({ $0 > 0 }).count > 1 { lineEnding = "混合换行" }
        else if crlf > 0 { lineEnding = LineEnding.windows.rawValue }
        else if cr > 0 { lineEnding = LineEnding.mac.rawValue }
        else { lineEnding = LineEnding.unix.rawValue }
    }
    func lineNumber(at offset: Int) -> Int {
        let position = min(max(0, offset), length)
        var low = 0, high = starts.count
        while low < high { let mid = low + (high - low) / 2; if starts[mid] <= position { low = mid + 1 } else { high = mid } }
        return max(0, low - 1) + 1
    }
    func position(in text: NSString, offset: Int) -> (line: Int, column: Int) {
        let position = min(max(0, offset), length), line = lineNumber(at: offset), start = starts[line - 1]
        let prefix = text.substring(with: NSRange(location: start, length: position - start))
        return (line, prefix.count + 1)
    }
}
