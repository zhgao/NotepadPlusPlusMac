import Foundation

// UTF-16 offsets match AppKit selections. Construct on a background queue.
struct TextMetrics {
    let starts: [Int]
    let length: Int
    let lineEnding: String
    init(_ text: String) {
        // Count AppKit UTF-16 offsets directly from the leading UTF-8 bytes.
        // A four-byte scalar occupies a surrogate pair. No full UTF-16 copy.
        var offsets = [0], crlf = 0, lf = 0, cr = 0, offset = 0
        var pendingCR = false
        for byte in text.utf8 {
            if pendingCR {
                pendingCR = false
                if byte == 10 {
                    offset += 1
                    crlf += 1
                    offsets.append(offset)
                    continue
                }
                cr += 1
                offsets.append(offset)
            }
            if byte >= 0x80 && byte < 0xC0 { continue }
            offset += byte >= 0xF0 ? 2 : 1
            if byte == 13 { pendingCR = true }
            else if byte == 10 { lf += 1; offsets.append(offset) }
        }
        if pendingCR { cr += 1; offsets.append(offset) }
        length = offset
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
