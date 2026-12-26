import Foundation

extension APIError {
    /// The Cloudflare error code, which `APIError.cloudflareError` messages carry as "(Code N)".
    var cloudflareCode: Int? {
        guard case .cloudflareError(let message) = self else { return nil }
        return PlanErrorTranslator.errorCode(in: message)
    }

    /// True when `error` is a Cloudflare error with one of `codes`.
    static func hasCloudflareCode(_ error: Error, in codes: Set<Int>) -> Bool {
        guard let code = (error as? APIError)?.cloudflareCode else { return false }
        return codes.contains(code)
    }
}

extension Result where Failure == Error {
    /// Runs `body` and captures its outcome, so one failed request in a group doesn't cancel the others.
    static func catching(_ body: () async throws -> Success) async -> Result<Success, Error> {
        do {
            return .success(try await body())
        } catch {
            return .failure(error)
        }
    }

    var value: Success? {
        if case .success(let value) = self { return value }
        return nil
    }

    var failure: Error? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
