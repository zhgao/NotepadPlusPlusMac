import AppKit
import PDFKit

@main struct Tests {
    static func main() throws {
        _ = NSApplication.shared
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: path) }
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595, height: 842)
        info.topMargin = 36; info.bottomMargin = 36
        info.leftMargin = 36; info.rightMargin = 36
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = path
        let text = "中文打印\n" + (0..<200).map { "row \($0) SELECT 123;" }.joined(separator: "\n") + "\nFINAL_MARKER"
        let operation = DocumentPrinting.operation(text: text, font: .monospacedSystemFont(ofSize: 13, weight: .regular), printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        precondition(operation.run())
        let pdf = PDFDocument(url: path)!
        precondition(pdf.pageCount > 1)

        precondition(pdf.string?.precomposedStringWithCompatibilityMapping.contains("中文打印") == true && pdf.string?.contains("FINAL_MARKER") == true)
        precondition((operation.view as? NSTextView)?.string == text)
        print("Paginated PDF printing passed: \(pdf.pageCount) pages")
    }
}
