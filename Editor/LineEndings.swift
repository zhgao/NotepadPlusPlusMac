import Foundation

enum LineEnding: String, CaseIterable {
    case windows = "Windows (CR LF)", unix = "Unix (LF)", mac = "Mac (CR)"
    var separator: String { switch self { case .windows: return "\r\n"; case .unix: return "\n"; case .mac: return "\r" } }
    static func convert(_ text: String, to ending: LineEnding) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\n", with: ending.separator)
    }
    static func description(_ text: String) -> String {
        let ns = text as NSString
        var crlf = 0, lf = 0, cr = 0, i = 0
        while i < ns.length { let c = ns.character(at: i); if c == 13 { if i + 1 < ns.length && ns.character(at: i + 1) == 10 { crlf += 1; i += 1 } else { cr += 1 } } else if c == 10 { lf += 1 }; i += 1 }
        if [crlf, lf, cr].filter({ $0 > 0 }).count > 1 { return "混合换行" }
        if crlf > 0 { return windows.rawValue }; if cr > 0 { return mac.rawValue }; return unix.rawValue
    }
}
