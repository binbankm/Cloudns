import Foundation

// MARK: - DNS Dig & Benchmark Diagnostic Models

public struct DNSAnswerItem: Identifiable, Equatable, Sendable {
    public var id: String { "\(name)|\(typeName)|\(data)" }
    public let name: String
    public let typeName: String
    public let ttl: Int
    public let data: String

    public init(name: String, typeName: String, ttl: Int, data: String) {
        self.name = name
        self.typeName = typeName
        self.ttl = ttl
        self.data = data
    }
}

public struct DNSLookupResult: Equatable, Sendable {
    /// DNS response code (0 = NOERROR, 3 = NXDOMAIN, 2 = SERVFAIL, …).
    public let status: Int
    public let answers: [DNSAnswerItem]
    public let latencyMs: Double
    /// The resolver's authenticated-data flag for this answer.
    public let isDNSSECValidated: Bool
    /// The answers in BIND zone-file form, for copying into a terminal.
    public let rawResponseRFC: String

    public init(
        status: Int,
        answers: [DNSAnswerItem],
        latencyMs: Double,
        isDNSSECValidated: Bool = false,
        rawResponseRFC: String = ""
    ) {
        self.status = status
        self.answers = answers
        self.latencyMs = latencyMs
        self.isDNSSECValidated = isDNSSECValidated
        self.rawResponseRFC = rawResponseRFC
    }
}

/// One resolver's result in the benchmark. A failed resolver has no latency; it is never
/// reported as a slow success.
public struct DNSBenchmarkItem: Identifiable, Equatable, Sendable {
    public var id: String { resolverName }
    public let resolverName: String
    public let resolverIP: String
    public let latencyMs: Double?
    public let resolvedRecords: [String]

    public var isSuccess: Bool { latencyMs != nil }

    public init(
        resolverName: String,
        resolverIP: String,
        latencyMs: Double? = nil,
        resolvedRecords: [String] = []
    ) {
        self.resolverName = resolverName
        self.resolverIP = resolverIP
        self.latencyMs = latencyMs
        self.resolvedRecords = resolvedRecords
    }
}

public struct DNSBenchmarkResult: Equatable, Sendable {
    /// Fastest first; failures last, in catalog order.
    public let items: [DNSBenchmarkItem]

    public init(items: [DNSBenchmarkItem]) {
        self.items = items
    }
}
