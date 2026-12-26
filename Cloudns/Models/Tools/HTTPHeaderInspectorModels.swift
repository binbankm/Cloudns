import Foundation

// MARK: - HTTP & Cache Inspection Models

/// One HTTP response as inspected. Shared by the HTTP tool and the Worker tester; fields a
/// caller did not measure stay `nil` instead of being estimated.
public struct HTTPInspectionResult: Equatable, Sendable {
    /// Final URL after redirects (the requested URL when nothing redirected).
    public let url: String
    public let statusCode: Int
    public let statusText: String
    public let headers: [HTTPHeaderItem]
    public let cfRay: String?
    public let cfCacheStatus: String?
    public let server: String?
    /// Whole request duration in milliseconds.
    public let durationMs: Double
    public let contentEncoding: String?
    public let contentType: String?
    /// Negotiated protocol from the connection metrics (`h2`, `h3`, `http/1.1`), when known.
    public let httpVersion: String?
    /// The response advertised HTTP/3 in `Alt-Svc`.
    public let isHTTP3Supported: Bool
    public let responseBody: String?

    public init(
        url: String,
        statusCode: Int,
        statusText: String,
        headers: [HTTPHeaderItem],
        cfRay: String? = nil,
        cfCacheStatus: String? = nil,
        server: String? = nil,
        durationMs: Double,
        contentEncoding: String? = nil,
        contentType: String? = nil,
        httpVersion: String? = nil,
        isHTTP3Supported: Bool = false,
        responseBody: String? = nil
    ) {
        self.url = url
        self.statusCode = statusCode
        self.statusText = statusText
        self.headers = headers
        self.cfRay = cfRay
        self.cfCacheStatus = cfCacheStatus
        self.server = server
        self.durationMs = durationMs
        self.contentEncoding = contentEncoding
        self.contentType = contentType
        self.httpVersion = httpVersion
        self.isHTTP3Supported = isHTTP3Supported
        self.responseBody = responseBody
    }
}
