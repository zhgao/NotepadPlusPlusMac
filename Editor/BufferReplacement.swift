import Foundation

enum BufferReplacement {
    struct Document {
        let id: UUID
        let text: String
        let editable: Bool
    }
    struct Edit {
        let documentID: UUID
        let original: String
        let replacement: String
        let count: Int
    }
    struct Plan {
        let documents: [Document]
        let edits: [Edit]
        let skippedReadOnly: Int
        var count: Int { edits.reduce(0) { $0 + $1.count } }
    }
    enum ApplyResult { case applied, stale, refused(appliedDocuments: Int) }
    enum PreparationError: LocalizedError {
        case cancelled
        var errorDescription: String? { "替换已取消，未更改任何文档" }
    }
    static func prepare(_ documents: [Document], query: String, replacement: String, options: SearchOptions, cancellation: SearchCancellation) throws -> Plan {
        let expression = try SearchEngine.expression(query, options: options)
        let template = options.regex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        var edits: [Edit] = [], skipped = 0
        for document in documents {
            if cancellation.isCancelled { throw PreparationError.cancelled }
            guard document.editable else { skipped += 1; continue }
            let text = document.text as NSString
            var result: NSMutableString?
            var position = 0, count = 0
            expression.enumerateMatches(in: document.text, options: [.reportProgress], range: NSRange(location: 0, length: text.length)) { match, _, stop in
                if cancellation.isCancelled { stop.pointee = true; return }
                guard let match else { return }
                if result == nil { result = NSMutableString(capacity: min(text.length, 64_000)) }
                result?.append(text.substring(with: NSRange(location: position, length: match.range.location - position)))
                result?.append(expression.replacementString(for: match, in: document.text, offset: 0, template: template))
                position = NSMaxRange(match.range); count += 1
            }
            if cancellation.isCancelled { throw PreparationError.cancelled }
            guard count > 0, let result else { continue }
            result.append(text.substring(from: position))
            let changed = result as String
            if !changed.utf8.elementsEqual(document.text.utf8) { edits.append(Edit(documentID: document.id, original: document.text, replacement: changed, count: count)) }
        }
        if cancellation.isCancelled { throw PreparationError.cancelled }
        return Plan(documents: documents, edits: edits, skippedReadOnly: skipped)
    }
    static func isCurrent(_ plan: Plan, documents: [Document]) -> Bool {
        guard plan.documents.count == documents.count, Set(documents.map(\.id)).count == documents.count,
              Set(plan.documents.map(\.id)).count == plan.documents.count else { return false }
        let current = Dictionary(uniqueKeysWithValues: documents.map { ($0.id, $0) })
        return plan.documents.allSatisfy { original in
            guard let document = current[original.id] else { return false }
            return document.editable == original.editable && document.text.utf8.elementsEqual(original.text.utf8)
        }
    }
}
