import Foundation
@main struct Tests {
    static func main() throws {
        let first = UUID(), second = UUID()
        let documents = [BufferSearch.Document(id: first, title: "未命名1", text: "SELECT id\r\nWHERE id = 1"), BufferSearch.Document(id: second, title: "草稿2", text: "😀 id ID identifier\rid")]
        let report = try BufferSearch.search(documents, query: "id", options: SearchOptions(wholeWord: true), cancellation: SearchCancellation())
        precondition(report.hits.count == 5 && report.scanned == 2 && report.matchingDocuments == 2)
        precondition(report.hits.map(\.line) == [1, 2, 1, 1, 2])
        precondition(report.hits[2].range == NSRange(location: 3, length: 2))
        precondition(BufferSearch.canNavigate(report.hits[2], text: documents[1].text))
        precondition(!BufferSearch.canNavigate(report.hits[2], text: "changed"))
        let limited = try BufferSearch.search(documents, query: "id", options: SearchOptions(), cancellation: SearchCancellation(), maxHits: 2)
        precondition(limited.hits.count == 2 && limited.truncated)
        let token = SearchCancellation(); token.cancel()
        let cancelled = try BufferSearch.search(documents, query: "id", options: SearchOptions(), cancellation: token)
        precondition(cancelled.hits.isEmpty && cancelled.cancelled && cancelled.scanned == 0)
        let zero = try BufferSearch.search([BufferSearch.Document(id: first, title: "z", text: "a\n")], query: "$", options: SearchOptions(regex: true), cancellation: SearchCancellation())
        precondition(zero.hits.last?.range == NSRange(location: 2, length: 0) && zero.hits.last?.line == 2)
        let long = String(repeating: "a", count: 100_000) + " needle " + String(repeating: "b", count: 100_000)
        let preview = try BufferSearch.search([BufferSearch.Document(id: first, title: "large", text: long)], query: "needle", options: SearchOptions(), cancellation: SearchCancellation())
        precondition(preview.hits.count == 1 && preview.hits[0].preview.contains("needle") && preview.hits[0].preview.utf16.count <= 302)
        do { _ = try BufferSearch.search(documents, query: "(", options: SearchOptions(regex: true), cancellation: SearchCancellation()); preconditionFailure("Invalid regex accepted") } catch {}
        print("Open-buffer result scanning, Unicode, line endings, zero-width matches, limits, preview and cancellation passed")
    }
}
