import Foundation
import CryptoKit

enum FileChangeCheck {
    enum Result { case unchanged, modified, missing }
    struct Observation {
        let state: Result
        let signature: Data?
    }
    static func observe(url: URL, original: Data) throws -> Observation {
        do {
            let data = try Data(contentsOf: url)
            if data == original { return Observation(state: .unchanged, signature: nil) }
            return Observation(state: .modified, signature: Data(SHA256.hash(data: data)))
        } catch {
            let error = error as NSError
            if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
                return Observation(state: .missing, signature: Data())
            }
            throw error
        }
    }
    static func check(url: URL, original: Data) throws -> Result {
        do { return try Data(contentsOf: url) == original ? .unchanged : .modified }
        catch {
            let error = error as NSError
            if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return .missing }
            throw error
        }
    }
}
