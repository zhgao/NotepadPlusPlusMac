import Foundation

enum FileChangeCheck {
    enum Result { case unchanged, modified, missing }
    static func check(url: URL, original: Data) throws -> Result {
        do { return try Data(contentsOf: url) == original ? .unchanged : .modified }
        catch {
            let error = error as NSError
            if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return .missing }
            throw error
        }
    }
}
