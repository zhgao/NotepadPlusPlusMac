import Foundation

enum ColumnEditor {
    enum Radix: Int, CaseIterable {
        case decimal = 10, hexadecimal = 16, octal = 8, binary = 2
        var title: String { switch self { case .decimal: return "十进制"; case .hexadecimal: return "十六进制"; case .octal: return "八进制"; case .binary: return "二进制" } }
    }
    enum Leading: Int, CaseIterable { case none, zeros, spaces
        var title: String { switch self { case .none: return "不补齐"; case .zeros: return "前导零"; case .spaces: return "前导空格" } }
    }
    struct Numbers: Equatable {
        var initial: Int64 = 1
        var step: Int64 = 1
        var repeatCount: Int64 = 1
        var radix: Radix = .decimal
        var leading: Leading = .none
        var uppercaseHex = true
    }
    enum Configuration: Equatable { case text(String), numbers(Numbers) }
    enum Failure: LocalizedError, Equatable {
        case invalid(String), overflow, tooLarge, cancelled
        var errorDescription: String? {
            switch self {
            case .invalid(let reason): return reason
            case .overflow: return "编号超出 64 位有符号整数范围，未修改文档"
            case .tooLarge: return "插入内容过大，请缩小范围（含补齐空白）"
            case .cancelled: return "已取消"
            }
        }
    }
    struct Scope { let selections: [MultiSelection.Selection]; let implicit: Bool }
    struct Prepared { let plan: MultiSelection.Plan; let count: Int; let sample: [String]; let implicit: Bool }
    static func parse(_ source: String, radix: Radix, field: String, empty: Int64) throws -> Int64 {
        let value = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return empty }
        guard let result = Int64(value, radix: radix.rawValue) else { throw Failure.invalid("\(field)不是有效的\(radix.title)整数，或超出 64 位范围") }
        return result
    }
    static func scope(_ string: String, selections: [MultiSelection.Selection], tabWidth: Int, cancellation: SearchCancellation) throws -> Scope {
        guard !cancellation.isCancelled else { throw Failure.cancelled }
        let text = string as NSString
        guard let normalized = MultiSelection.normalize(selections, length: text.length) else { throw Failure.invalid("选区无效，请重新选择") }
        if normalized.count > 1 || normalized.contains(where: { $0.columns != nil }) {
            return Scope(selections: MultiSelection.retargetColumns(string, selections: normalized, tabWidth: tabWidth), implicit: false)
        }
        let first = normalized[0], position = first.head ?? NSMaxRange(first.range), metrics = TextMetrics(string)
        let line = metrics.lineNumber(at: position) - 1, start = metrics.starts[line], width = min(16, max(1, tabWidth))
        var column = 0
        for scalar in text.substring(with: NSRange(location: start, length: position - start)).unicodeScalars {
            if scalar.value == 10 || scalar.value == 13 { break }
            column += scalar.value == 9 ? width - column % width : 1
        }
        guard first.prefix <= Int.max - column else { throw Failure.tooLarge }
        column += first.prefix
        guard !cancellation.isCancelled else { throw Failure.cancelled }
        var targets: [MultiSelection.Selection] = []
        targets.reserveCapacity(metrics.starts.count - line)
        for row in line..<metrics.starts.count {
            if row % 256 == 0 && cancellation.isCancelled { throw Failure.cancelled }
            let rowStart = metrics.starts[row], end = row + 1 < metrics.starts.count ? metrics.starts[row + 1] : text.length
            var rowColumn = 0, offset = rowStart
            for character in text.substring(with: NSRange(location: rowStart, length: end - rowStart)) {
                if rowColumn >= column || character == "\r\n" || character == "\n" || character == "\r" { break }
                // Keep Scintilla scalar columns but never insert inside a grapheme or a tab.
                let nextColumn = rowColumn + (character == "\t" ? width - rowColumn % width : character.unicodeScalars.count)
                if nextColumn > column { break }
                rowColumn = nextColumn
                offset += character.utf16.count
            }
            let atEnd = offset == text.length || (offset < text.length && (text.character(at: offset) == 10 || text.character(at: offset) == 13))
            targets.append(MultiSelection.Selection(NSRange(location: offset, length: 0), prefix: atEnd ? max(0, column - rowColumn) : 0))
        }
        return Scope(selections: targets, implicit: true)
    }
    static func values(_ configuration: Configuration, count: Int, cancellation: SearchCancellation = SearchCancellation(), maxInsertedUnits: Int = 32_000_000) throws -> [String] {
        guard count > 0 else { throw Failure.invalid("没有可编辑的位置") }
        guard count <= maxInsertedUnits else { throw Failure.tooLarge }
        guard !cancellation.isCancelled else { throw Failure.cancelled }
        switch configuration {
        case .text(let text):
            guard !text.isEmpty else { throw Failure.invalid("请输入要插入的文本") }
            guard text.rangeOfCharacter(from: .newlines) == nil else { throw Failure.invalid("列文本不能包含换行符") }
            guard text.utf16.count <= maxInsertedUnits / count else { throw Failure.tooLarge }
            return Array(repeating: text, count: count)
        case .numbers(let settings):
            guard settings.repeatCount >= 0 else { throw Failure.invalid("重复次数不能为负数") }
            let repeats = max(1, settings.repeatCount)
            var current = settings.initial, remaining = repeats, result: [String] = [], total = 0
            result.reserveCapacity(count)
            for index in 0..<count {
                if index % 256 == 0 && cancellation.isCancelled { throw Failure.cancelled }
                let value = String(current, radix: settings.radix.rawValue, uppercase: settings.uppercaseHex)
                guard value.utf16.count <= maxInsertedUnits - total else { throw Failure.tooLarge }
                total += value.utf16.count; result.append(value)
                remaining -= 1
                if remaining == 0 && index + 1 < count {
                    let next = current.addingReportingOverflow(settings.step)
                    guard !next.overflow else { throw Failure.overflow }
                    current = next.partialValue; remaining = repeats
                }
            }
            if settings.leading != .none {
                let width = result.map(\.utf16.count).max() ?? 0
                guard width <= maxInsertedUnits / count else { throw Failure.tooLarge }
                result = result.map { value in
                    let padding = String(repeating: settings.leading == .zeros ? "0" : " ", count: width - value.utf16.count)
                    if settings.leading == .zeros && value.hasPrefix("-") { return "-" + padding + value.dropFirst() }
                    return padding + value
                }
            }
            return result
        }
    }
    static func prepare(_ string: String, selections: [MultiSelection.Selection], configuration: Configuration, tabWidth: Int, cancellation: SearchCancellation = SearchCancellation(), maxInsertedUnits: Int = 32_000_000) throws -> Prepared {
        let target = try scope(string, selections: selections, tabWidth: tabWidth, cancellation: cancellation)
        let values = try values(configuration, count: target.selections.count, cancellation: cancellation, maxInsertedUnits: maxInsertedUnits)
        var inserted = 0, delta = 0, selected: [MultiSelection.Selection] = []
        for (index, selection) in target.selections.enumerated() {
            if index % 256 == 0 && cancellation.isCancelled { throw Failure.cancelled }
            let value = values[index], units = value.utf16.count
            guard selection.prefix <= maxInsertedUnits - inserted,
                  units <= maxInsertedUnits - inserted - selection.prefix,
                  selection.suffix <= maxInsertedUnits - inserted - selection.prefix - units else { throw Failure.tooLarge }
            let required = selection.prefix + units + selection.suffix
            inserted += required
            if !target.implicit || index == 0 {
                selected.append(MultiSelection.Selection(NSRange(location: selection.range.location + delta + selection.prefix + (target.implicit ? units : 0), length: target.implicit ? 0 : units)))
            }
            delta += required - selection.range.length
        }
        guard !cancellation.isCancelled else { throw Failure.cancelled }
        guard let plan = MultiSelection.replacing(string, selections: target.selections, values: values) else { throw Failure.invalid("编辑范围冲突，请重新选择") }
        guard !cancellation.isCancelled else { throw Failure.cancelled }
        let result = MultiSelection.Plan(range: plan.range, replacement: plan.replacement, selections: selected, changes: plan.changes, inverse: plan.inverse)
        let sample = values.prefix(5).map { value -> String in
            let excerpt = value.prefix(81)
            return excerpt.count > 80 ? String(excerpt.prefix(80)) + "…" : String(excerpt)
        }
        return Prepared(plan: result, count: target.selections.count, sample: sample, implicit: target.implicit)
    }
}
